// Kociemba two-phase solver behind the solve contract of TDD §7.3 (S1-05).
//
// Internal to the core; the C interface (S1-08) wraps it. The search is a C++ port of
// min2phase_rust (D-003, licence in licenses/min2phase_rust.txt); this header and solver.cpp
// are project code.
//
// Contract:
// - invalid_state: start or target is not a valid, solvable cubie state.
// - Target states: to reach P from A the solver solves P⁻¹·A = multiply(inverse(P), A) and
//   returns moves to apply from A.
// - ok: a solution of at most max_length moves (HTM) was found and verified, or, if that search
//   ran out of its share of the budget, one of at most fallback_length moves; zero moves when
//   start already equals the target.
// - budget_exhausted: no solution within the budget (deadline = now + budget on the monotonic
//   clock). Also returned if the search ends without a solution of at most max_length moves,
//   which only happens for very small max_length. Retryable; moves are empty.
// - cancelled: *cancel was set before a result was returned. Moves are empty.
// - tables_unavailable: the solver tables could not be built. Retryable (the next call tries
//   again).
// - internal_error: the solution failed replay verification, or an exception escaped. Moves
//   are empty, so nothing unverified is ever played back.
// Every solution is replayed from the original start with apply_move and must equal the target
// (or solved) exactly.
//
// Thread safety: solve may be called from several threads at once. The tables are built once,
// lazily, and shared read-only; all search state is per call.
#pragma once

#include <atomic>
#include <chrono>
#include <cstdint>
#include <optional>
#include <vector>

#include "cube_model.h"
#include "moves.h"

namespace rubik {

enum class SolveOutcome { ok, invalid_state, budget_exhausted, cancelled, tables_unavailable, internal_error };

struct SolveRequest {
    CubieCube start;
    std::optional<CubieCube> target;                                     // nullopt = solved
    std::chrono::steady_clock::duration budget = std::chrono::seconds(2);  // deadline = now + budget
    int max_length = 21;                                                 // preferred maximum (HTM), clamped to 0..25
    const std::atomic<bool> *cancel = nullptr;                           // checked periodically
    // Longer limit tried if no solution of at most max_length is found in time; a value not
    // greater than max_length (e.g. 0) means none. With a fallback, the max_length search gets
    // the first 3/4 of the budget (kPrimaryBudgetShare*) and the fallback search the rest.
    int fallback_length = 0;
};

struct SolveResult {
    SolveOutcome outcome;
    std::vector<Move> moves;
};

SolveResult solve(const SolveRequest &request);

// Share of the budget the max_length search gets when a fallback length is set (3/4).
constexpr int kPrimaryBudgetShareNum = 3;
constexpr int kPrimaryBudgetShareDen = 4;

// Builds and verifies the shared solver tables now instead of on the first solve. Returns
// false if they cannot be built or fail verification (solve would then report
// tables_unavailable). A failed build is not cached: the next call tries again.
bool prepare_solver_tables();

// The repair action behind "Solver data needs repair" (TDD §2.4): discards the shared tables
// and builds and verifies them again. Returns true if the solver is usable afterwards.
bool repair_solver_tables();

// What a fresh table build produces, for diagnostics and for pinning the checksum (S1-06).
struct SolverTableInfo {
    int format_version = 0;
    const char *generator = "";
    uint64_t expected_checksum = 0;
    bool built = false;      // build_tables completed its own consistency checks
    uint64_t checksum = 0;   // of this build
    bool bounds_ok = false;
};
SolverTableInfo solver_table_info();

// "ok", "invalid_state", ... as in TDD §7.3.
const char *outcome_name(SolveOutcome outcome);

// True if `cube` holds each piece exactly once with orientations in range and is solvable.
bool is_valid_solvable(const CubieCube &cube);

// Testing only: hooks that make the rare outcomes reachable from the core tests. Each affects
// exactly one later call and is never used by the CLI or the apps.
namespace solver_testing {
// Drops the shared tables and makes the next table build fail ("missing"), so the next solve
// (or prepare_solver_tables) reports tables_unavailable. The build after that succeeds again.
void fail_next_table_build();
// Drops the shared tables and changes one value of the next build before it is verified
// ("corrupt"), so verification rejects it and the next solve reports tables_unavailable.
void corrupt_next_table_build();
// Changes the next solution found before it is verified, so that solve reports internal_error.
void corrupt_next_solution();
}  // namespace solver_testing

}  // namespace rubik
