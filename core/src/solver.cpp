// Solve contract of TDD §7.3 around the min2phase_rust port (S1-05). Project code: the search
// itself is in solver_search.cpp and solver_tables.cpp.
#include "solver.h"

#include <algorithm>

#include <array>
#include <memory>
#include <mutex>
#include <utility>

#include "solver_min2phase.h"
#include "solver_table_check.h"

namespace rubik {

namespace {

std::atomic<bool> g_fail_next_table_build{false};
std::atomic<bool> g_corrupt_next_table_build{false};
std::atomic<bool> g_corrupt_next_solution{false};

std::mutex g_tables_mutex;
std::shared_ptr<const min2phase::Tables> g_tables;  // guarded by g_tables_mutex

// Builds and verifies a fresh set of tables, or returns nullptr. Caller holds the mutex.
std::shared_ptr<const min2phase::Tables> build_verified_tables() {
    if (g_fail_next_table_build.exchange(false)) return nullptr;  // "missing" (testing)
    std::unique_ptr<min2phase::Tables> built;
    try {
        built = min2phase::build_tables();
    } catch (...) {
        return nullptr;
    }
    if (g_corrupt_next_table_build.exchange(false)) built->slice_flip_prun[17] ^= 0x10u;  // testing
    if (!min2phase::verify_tables(*built)) return nullptr;
    return std::shared_ptr<const min2phase::Tables>(std::move(built));
}

// The shared tables, built and verified on first use (S1-06, D-011). A build that fails
// verification is not cached, so the next call repairs it by building again (TDD §7.3).
std::shared_ptr<const min2phase::Tables> acquire_tables() {
    const std::lock_guard<std::mutex> lock(g_tables_mutex);
    if (!g_tables) g_tables = build_verified_tables();
    return g_tables;
}

min2phase::Cubie to_min2phase(const CubieCube &c) {
    min2phase::Cubie m{};
    for (size_t i = 0; i < kCornerCount; ++i) m.ca[i] = static_cast<uint8_t>(c.cp[i] | (c.co[i] << 3));
    for (size_t i = 0; i < kEdgeCount; ++i) m.ea[i] = static_cast<uint8_t>((c.ep[i] << 1) | c.eo[i]);
    return m;
}

std::chrono::steady_clock::time_point deadline_after(std::chrono::steady_clock::duration budget) {
    using clock = std::chrono::steady_clock;
    const clock::time_point now = clock::now();
    if (budget >= clock::time_point::max() - now) return clock::time_point::max();
    return now + budget;
}

bool cancelled(const SolveRequest &request) {
    return request.cancel != nullptr && request.cancel->load(std::memory_order_relaxed);
}

SolveResult outcome_only(SolveOutcome outcome) { return SolveResult{outcome, {}}; }

SolveResult solve_unchecked(const SolveRequest &request) {
    const std::chrono::steady_clock::time_point deadline = deadline_after(request.budget);
    if (!is_valid_solvable(request.start)) return outcome_only(SolveOutcome::invalid_state);
    if (request.target && !is_valid_solvable(*request.target)) return outcome_only(SolveOutcome::invalid_state);
    if (cancelled(request)) return outcome_only(SolveOutcome::cancelled);

    // Already at the target: ok with zero moves (TDD §7.3), whatever the budget, without a
    // search or the tables.
    const CubieCube goal = request.target ? *request.target : CubieCube::solved();
    if (request.start == goal) return SolveResult{SolveOutcome::ok, {}};

    const std::shared_ptr<const min2phase::Tables> tables = acquire_tables();
    if (!tables) return outcome_only(SolveOutcome::tables_unavailable);

    // P⁻¹·A: the start expressed relative to the target (TDD §7.3).
    const CubieCube relative = multiply(inverse(goal), request.start);

    // With a longer fallback, the preferred length gets the first part of the budget and the
    // fallback the rest (TDD §7.3; corpus finding in S1-07: a few positions need over 2 s at
    // 21 HTM but milliseconds at 22).
    const int max_length = std::clamp(request.max_length, 0, 25);
    const int fallback = std::clamp(request.fallback_length, 0, 25);
    const bool has_fallback = fallback > max_length;
    min2phase::SearchLimits limits;
    limits.cancel = request.cancel;
    limits.deadline = deadline;
    if (has_fallback) {
        const auto now = std::chrono::steady_clock::now();
        if (deadline > now) {
            limits.deadline = now + (deadline - now) * kPrimaryBudgetShareNum / kPrimaryBudgetShareDen;
        }
    }
    min2phase::SearchResult found = min2phase::search(*tables, to_min2phase(relative), max_length, limits);
    if (has_fallback && found.status != min2phase::SearchStatus::found && !cancelled(request)) {
        limits.deadline = deadline;
        found = min2phase::search(*tables, to_min2phase(relative), fallback, limits);
    }

    if (cancelled(request)) return outcome_only(SolveOutcome::cancelled);
    if (found.status != min2phase::SearchStatus::found) return outcome_only(SolveOutcome::budget_exhausted);

    std::vector<Move> moves;
    moves.reserve(found.moves.size());
    for (int index : found.moves) {
        if (index < 0 || index >= kMoveCount) return outcome_only(SolveOutcome::internal_error);
        moves.push_back(move_from_index(index));
    }
    if (g_corrupt_next_solution.exchange(false)) moves.push_back(Move{FACE_U, 1});

    // Verification: replay from the original, immutable start with the shared move model.
    CubieCube replay = request.start;
    for (const Move &move : moves) replay = apply_move(replay, move);
    const int limit = has_fallback ? fallback : max_length;
    if (replay != goal || moves.size() > static_cast<size_t>(limit)) {
        return outcome_only(SolveOutcome::internal_error);
    }
    return SolveResult{SolveOutcome::ok, std::move(moves)};
}

}  // namespace

bool is_valid_solvable(const CubieCube &cube) {
    std::array<bool, kCornerCount> corner_seen{};
    std::array<bool, kEdgeCount> edge_seen{};
    for (size_t i = 0; i < kCornerCount; ++i) {
        if (cube.cp[i] >= kCornerCount || corner_seen[cube.cp[i]] || cube.co[i] > 2) return false;
        corner_seen[cube.cp[i]] = true;
    }
    for (size_t i = 0; i < kEdgeCount; ++i) {
        if (cube.ep[i] >= kEdgeCount || edge_seen[cube.ep[i]] || cube.eo[i] > 1) return false;
        edge_seen[cube.ep[i]] = true;
    }
    return is_solvable(cube);
}

SolveResult solve(const SolveRequest &request) {
    try {
        return solve_unchecked(request);
    } catch (...) {
        return outcome_only(SolveOutcome::internal_error);
    }
}

bool prepare_solver_tables() {
    try {
        return acquire_tables() != nullptr;
    } catch (...) {
        return false;
    }
}

bool repair_solver_tables() {
    try {
        const std::lock_guard<std::mutex> lock(g_tables_mutex);
        g_tables.reset();  // solves in progress keep their own reference
        g_tables = build_verified_tables();
        return g_tables != nullptr;
    } catch (...) {
        return false;
    }
}

SolverTableInfo solver_table_info() {
    SolverTableInfo info;
    info.format_version = min2phase::kTableFormatVersion;
    info.generator = min2phase::kTableGenerator;
    info.expected_checksum = min2phase::kExpectedTableChecksum;
    try {
        std::unique_ptr<min2phase::Tables> built = min2phase::build_tables();
        info.built = true;
        info.checksum = min2phase::table_checksum(*built);
        info.bounds_ok = min2phase::table_bounds_ok(*built);
    } catch (...) {
    }
    return info;
}

const char *outcome_name(SolveOutcome outcome) {
    switch (outcome) {
        case SolveOutcome::ok: return "ok";
        case SolveOutcome::invalid_state: return "invalid_state";
        case SolveOutcome::budget_exhausted: return "budget_exhausted";
        case SolveOutcome::cancelled: return "cancelled";
        case SolveOutcome::tables_unavailable: return "tables_unavailable";
        case SolveOutcome::internal_error: return "internal_error";
    }
    return "unknown";
}

namespace solver_testing {

void fail_next_table_build() {
    const std::lock_guard<std::mutex> lock(g_tables_mutex);
    g_tables.reset();
    g_fail_next_table_build.store(true);
}

void corrupt_next_table_build() {
    const std::lock_guard<std::mutex> lock(g_tables_mutex);
    g_tables.reset();
    g_corrupt_next_table_build.store(true);
}
void corrupt_next_solution() { g_corrupt_next_solution.store(true); }

}  // namespace solver_testing

}  // namespace rubik
