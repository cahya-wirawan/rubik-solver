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
// - ok: a solution of at most max_length moves (HTM) was found and verified; zero moves when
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
};

struct SolveResult {
    SolveOutcome outcome;
    std::vector<Move> moves;
};

SolveResult solve(const SolveRequest &request);

// Builds the shared solver tables now instead of on the first solve. Returns false if they
// cannot be built (solve would then report tables_unavailable).
bool prepare_solver_tables();

// "ok", "invalid_state", ... as in TDD §7.3.
const char *outcome_name(SolveOutcome outcome);

// True if `cube` holds each piece exactly once with orientations in range and is solvable.
bool is_valid_solvable(const CubieCube &cube);

// Testing only: hooks that make the rare outcomes reachable from the core tests. Each affects
// exactly one later call and is never used by the CLI or the apps.
namespace solver_testing {
// Drops the shared tables and makes the next table build fail, so the next solve (or
// prepare_solver_tables) reports tables_unavailable. The build after that succeeds again.
void fail_next_table_build();
// Changes the next solution found before it is verified, so that solve reports internal_error.
void corrupt_next_solution();
}  // namespace solver_testing

}  // namespace rubik
