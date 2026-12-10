// C interface of moves on states and of the solver: rubik_apply_moves, the cancellation token,
// rubik_solve and rubik_prepare_solver (S1-08). Project code.
#include <atomic>
#include <chrono>
#include <cstring>
#include <new>
#include <optional>

#include "cube_model.h"
#include "moves.h"
#include "rubik/rubik.h"
#include "solver.h"

struct rubik_cancel_token {
    std::atomic<bool> cancelled{false};
};

namespace {

// The cubie state of `length` facelets if rubik_validate finds them legal and solvable.
std::optional<rubik::CubieCube> legal_state(const char *facelets, size_t length) {
    rubik_validation validation;
    if (rubik_validate(facelets, length, &validation) != RUBIK_STATUS_OK || validation.failure_count != 0) {
        return std::nullopt;
    }
    rubik::CubieCube cube;
    std::memcpy(cube.cp.data(), validation.cubies.cp, cube.cp.size());
    std::memcpy(cube.co.data(), validation.cubies.co, cube.co.size());
    std::memcpy(cube.ep.data(), validation.cubies.ep, cube.ep.size());
    std::memcpy(cube.eo.data(), validation.cubies.eo, cube.eo.size());
    return cube;
}

rubik_solve_outcome to_c(rubik::SolveOutcome outcome) {
    switch (outcome) {
        case rubik::SolveOutcome::ok: return RUBIK_SOLVE_OK;
        case rubik::SolveOutcome::invalid_state: return RUBIK_SOLVE_INVALID_STATE;
        case rubik::SolveOutcome::budget_exhausted: return RUBIK_SOLVE_BUDGET_EXHAUSTED;
        case rubik::SolveOutcome::cancelled: return RUBIK_SOLVE_CANCELLED;
        case rubik::SolveOutcome::tables_unavailable: return RUBIK_SOLVE_TABLES_UNAVAILABLE;
        case rubik::SolveOutcome::internal_error: return RUBIK_SOLVE_INTERNAL_ERROR;
    }
    return RUBIK_SOLVE_INTERNAL_ERROR;
}

}  // namespace

extern "C" rubik_status rubik_apply_moves(const char *facelets, size_t length, const rubik_move *moves,
                                          uint32_t move_count, char out_facelets[RUBIK_FACELET_COUNT]) {
    if (!out_facelets || (!facelets && length > 0) || (!moves && move_count > 0)) return RUBIK_STATUS_INVALID_ARGUMENT;
    for (uint32_t i = 0; i < move_count; ++i) {
        if (moves[i].face < RUBIK_FACE_U || moves[i].face > RUBIK_FACE_B || moves[i].quarter_turns < 1 ||
            moves[i].quarter_turns > 3) {
            return RUBIK_STATUS_INVALID_ARGUMENT;
        }
    }
    try {
        auto state = legal_state(facelets, length);
        if (!state) return RUBIK_STATUS_INVALID_STATE;
        for (uint32_t i = 0; i < move_count; ++i) {
            const rubik::Move move{static_cast<rubik::Face>(moves[i].face), static_cast<uint8_t>(moves[i].quarter_turns)};
            *state = rubik::apply_move(*state, move);
        }
        const rubik::Facelets result = rubik::to_facelets(*state);
        std::memcpy(out_facelets, result.data(), result.size());
        return RUBIK_STATUS_OK;
    } catch (...) {
        return RUBIK_STATUS_INTERNAL_ERROR;
    }
}

extern "C" rubik_cancel_token *rubik_cancel_token_create(void) {
    return new (std::nothrow) rubik_cancel_token();
}

extern "C" void rubik_cancel_token_cancel(rubik_cancel_token *token) {
    if (token) token->cancelled.store(true);
}

extern "C" void rubik_cancel_token_destroy(rubik_cancel_token *token) {
    delete token;
}

extern "C" rubik_status rubik_solve(const rubik_solve_request *request, rubik_solve_result *out) {
    if (!request || !out || (!request->facelets && request->facelets_length > 0) ||
        (!request->target && request->target_length > 0) || request->max_length < 0 ||
        request->max_length > RUBIK_MAX_SOLUTION_MOVES ||
        request->fallback_length < 0 || request->fallback_length > RUBIK_MAX_SOLUTION_MOVES) {
        return RUBIK_STATUS_INVALID_ARGUMENT;
    }
    try {
        std::memset(out, 0, sizeof(*out));
        const auto start = legal_state(request->facelets, request->facelets_length);
        std::optional<rubik::CubieCube> target;
        if (request->target) {
            target = legal_state(request->target, request->target_length);
            if (!target) {
                out->outcome = RUBIK_SOLVE_INVALID_STATE;
                return RUBIK_STATUS_OK;
            }
        }
        if (!start) {
            out->outcome = RUBIK_SOLVE_INVALID_STATE;
            return RUBIK_STATUS_OK;
        }
        rubik::SolveRequest solve_request{*start, target, std::chrono::milliseconds(request->budget_ms),
                                          request->max_length,
                                          request->cancel ? &request->cancel->cancelled : nullptr,
                                          request->fallback_length};
        const rubik::SolveResult result = rubik::solve(solve_request);
        out->outcome = to_c(result.outcome);
        if (result.outcome == rubik::SolveOutcome::ok) {
            if (result.moves.size() > RUBIK_MAX_SOLUTION_MOVES) {
                out->outcome = RUBIK_SOLVE_INTERNAL_ERROR;
                return RUBIK_STATUS_OK;
            }
            out->move_count = static_cast<uint32_t>(result.moves.size());
            for (size_t i = 0; i < result.moves.size(); ++i) {
                out->moves[i].face = result.moves[i].face;
                out->moves[i].quarter_turns = result.moves[i].quarter_turns;
            }
        }
        return RUBIK_STATUS_OK;
    } catch (...) {
        return RUBIK_STATUS_INTERNAL_ERROR;
    }
}

extern "C" rubik_status rubik_prepare_solver(int32_t repair, int32_t *ready) {
    if (!ready) return RUBIK_STATUS_INVALID_ARGUMENT;
    try {
        *ready = (repair ? rubik::repair_solver_tables() : rubik::prepare_solver_tables()) ? 1 : 0;
        return RUBIK_STATUS_OK;
    } catch (...) {
        return RUBIK_STATUS_INTERNAL_ERROR;
    }
}
