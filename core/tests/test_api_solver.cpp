// C interface of moves and solving (S1-08): rubik_apply_moves, cancellation tokens, rubik_solve,
// rubik_prepare_solver. Every rubik_status and every rubik_solve_outcome is reached here; the
// rare outcomes through the solver_testing hooks.
#include <chrono>
#include <cstring>
#include <fstream>
#include <string>
#include <thread>
#include <vector>

#include "check.h"
#include "rubik/rubik.h"
#include "solver.h"

namespace {

const std::string kSolved = "UUUUUUUUURRRRRRRRRFFFFFFFFFDDDDDDDDDLLLLLLLLLBBBBBBBBB";
const char *kSuperflip = "U R2 F B R B2 R U2 L B2 R U' D' R2 F R' L B2 U2 F2";

std::vector<rubik_move> parse(const std::string &text) {
    rubik_parse_result r;
    CHECK_EQ(rubik_parse_moves(text.data(), text.size(), RUBIK_NOTATION_GRAMMAR_VERSION, &r), RUBIK_STATUS_OK);
    CHECK_EQ(r.error, RUBIK_PARSE_OK);
    return std::vector<rubik_move>(r.moves, r.moves + r.move_count);
}

std::string play(const std::string &facelets, const std::vector<rubik_move> &moves, rubik_status *status = nullptr) {
    char out[RUBIK_FACELET_COUNT];
    const rubik_status s = rubik_apply_moves(facelets.data(), facelets.size(), moves.data(),
                                             static_cast<uint32_t>(moves.size()), out);
    if (status) *status = s;
    return s == RUBIK_STATUS_OK ? std::string(out, RUBIK_FACELET_COUNT) : std::string();
}

rubik_solve_request request_for(const std::string &start, uint32_t budget_ms = 10000, int32_t max_length = 21) {
    rubik_solve_request r;
    std::memset(&r, 0, sizeof(r));
    r.facelets = start.data();
    r.facelets_length = start.size();
    r.budget_ms = budget_ms;
    r.max_length = max_length;
    return r;
}

rubik_solve_result solve(const rubik_solve_request &request) {
    rubik_solve_result result;
    std::memset(&result, 0xab, sizeof(result));
    CHECK_EQ(rubik_solve(&request, &result), RUBIK_STATUS_OK);
    return result;
}

std::vector<rubik_move> moves_of(const rubik_solve_result &r) {
    return std::vector<rubik_move>(r.moves, r.moves + r.move_count);
}

}  // namespace

TEST_CASE("api apply: every line of the golden move fixture") {
    std::ifstream in(std::string(RUBIK_SPEC_DIR) + "/fixtures/moves.txt");
    std::string line;
    int rows = 0;
    while (std::getline(in, line)) {
        if (line.empty() || line[0] == '#') continue;
        const size_t tab = line.find('\t');
        CHECK_EQ(play(kSolved, parse(line.substr(0, tab))), line.substr(tab + 1));
        ++rows;
    }
    CHECK(rows >= 23);
}

TEST_CASE("api apply: zero moves returns the state; moves may then be NULL") {
    char out[RUBIK_FACELET_COUNT];
    CHECK_EQ(rubik_apply_moves(kSolved.data(), kSolved.size(), nullptr, 0, out), RUBIK_STATUS_OK);
    CHECK_EQ(std::string(out, RUBIK_FACELET_COUNT), kSolved);
}

TEST_CASE("api apply: invalid state and invalid arguments") {
    rubik_status status = RUBIK_STATUS_OK;
    std::string twisted = kSolved;
    std::swap(twisted[8], twisted[9]);  // reflected corner
    play(twisted, parse("R"), &status);
    CHECK_EQ(status, RUBIK_STATUS_INVALID_STATE);
    play(kSolved.substr(0, 53), parse("R"), &status);
    CHECK_EQ(status, RUBIK_STATUS_INVALID_STATE);

    char out[RUBIK_FACELET_COUNT];
    const rubik_move bad_face{6, 1};
    const rubik_move bad_turns{RUBIK_FACE_R, 4};
    const rubik_move zero_turns{RUBIK_FACE_R, 0};
    CHECK_EQ(rubik_apply_moves(kSolved.data(), kSolved.size(), &bad_face, 1, out), RUBIK_STATUS_INVALID_ARGUMENT);
    CHECK_EQ(rubik_apply_moves(kSolved.data(), kSolved.size(), &bad_turns, 1, out), RUBIK_STATUS_INVALID_ARGUMENT);
    CHECK_EQ(rubik_apply_moves(kSolved.data(), kSolved.size(), &zero_turns, 1, out), RUBIK_STATUS_INVALID_ARGUMENT);
    CHECK_EQ(rubik_apply_moves(kSolved.data(), kSolved.size(), nullptr, 1, out), RUBIK_STATUS_INVALID_ARGUMENT);
    CHECK_EQ(rubik_apply_moves(kSolved.data(), kSolved.size(), &bad_turns, 0, nullptr), RUBIK_STATUS_INVALID_ARGUMENT);
    CHECK_EQ(rubik_apply_moves(nullptr, 54, nullptr, 0, out), RUBIK_STATUS_INVALID_ARGUMENT);
}

TEST_CASE("api solve: ok, and the moves replay to solved through the API") {
    const std::string start = play(kSolved, parse("R U2 F' L D B2 R' U F2 D' L2 B U' R2 F D L'"));
    const rubik_solve_result r = solve(request_for(start));
    CHECK_EQ(r.outcome, RUBIK_SOLVE_OK);
    CHECK(r.move_count > 0 && r.move_count <= 21);
    CHECK_EQ(play(start, moves_of(r)), kSolved);
}

TEST_CASE("api solve: already solved gives ok with zero moves") {
    const rubik_solve_result r = solve(request_for(kSolved));
    CHECK_EQ(r.outcome, RUBIK_SOLVE_OK);
    CHECK_EQ(r.move_count, 0u);
}

TEST_CASE("api solve: target state") {
    const std::string start = play(kSolved, parse("F2 D' R U' B L2"));
    const std::string target = play(kSolved, parse("L2 R2 U2 D2 F2 B2"));
    rubik_solve_request request = request_for(start);
    request.target = target.data();
    request.target_length = target.size();
    const rubik_solve_result r = solve(request);
    CHECK_EQ(r.outcome, RUBIK_SOLVE_OK);
    CHECK_EQ(play(start, moves_of(r)), target);
}

TEST_CASE("api solve: invalid start or target is an outcome, not a status") {
    std::string bad = kSolved;
    std::swap(bad[5], bad[7]);  // UR and UF edges exchanged, colours kept: parity
    std::swap(bad[10], bad[19]);
    rubik_solve_result r = solve(request_for(bad));
    CHECK_EQ(r.outcome, RUBIK_SOLVE_INVALID_STATE);
    CHECK_EQ(r.move_count, 0u);

    rubik_solve_request request = request_for(kSolved);
    request.target = bad.data();
    request.target_length = bad.size();
    r = solve(request);
    CHECK_EQ(r.outcome, RUBIK_SOLVE_INVALID_STATE);

    request.target_length = 0;  // non-NULL target must be 54 letters
    r = solve(request);
    CHECK_EQ(r.outcome, RUBIK_SOLVE_INVALID_STATE);
}

TEST_CASE("api solve: invalid arguments") {
    rubik_solve_result result;
    rubik_solve_request request = request_for(kSolved);
    CHECK_EQ(rubik_solve(nullptr, &result), RUBIK_STATUS_INVALID_ARGUMENT);
    CHECK_EQ(rubik_solve(&request, nullptr), RUBIK_STATUS_INVALID_ARGUMENT);
    request.max_length = -1;
    CHECK_EQ(rubik_solve(&request, &result), RUBIK_STATUS_INVALID_ARGUMENT);
    request.max_length = RUBIK_MAX_SOLUTION_MOVES + 1;
    CHECK_EQ(rubik_solve(&request, &result), RUBIK_STATUS_INVALID_ARGUMENT);
    request = request_for(kSolved);
    request.facelets = nullptr;
    CHECK_EQ(rubik_solve(&request, &result), RUBIK_STATUS_INVALID_ARGUMENT);
    request = request_for(kSolved);
    request.target_length = 54;  // with a NULL target
    CHECK_EQ(rubik_solve(&request, &result), RUBIK_STATUS_INVALID_ARGUMENT);
}

TEST_CASE("api solve: budget exhausted (superflip needs 20 moves; 19 allowed)") {
    const std::string start = play(kSolved, parse(kSuperflip));
    const rubik_solve_result r = solve(request_for(start, 50, 19));
    CHECK_EQ(r.outcome, RUBIK_SOLVE_BUDGET_EXHAUSTED);
    CHECK_EQ(r.move_count, 0u);
}

TEST_CASE("api solve: a token cancelled beforehand") {
    rubik_cancel_token *token = rubik_cancel_token_create();
    CHECK(token != nullptr);
    rubik_cancel_token_cancel(token);
    rubik_cancel_token_cancel(token);  // idempotent
    const std::string start = play(kSolved, parse("R U F"));
    rubik_solve_request request = request_for(start);
    request.cancel = token;
    const rubik_solve_result r = solve(request);
    CHECK_EQ(r.outcome, RUBIK_SOLVE_CANCELLED);
    CHECK_EQ(r.move_count, 0u);
    rubik_cancel_token_destroy(token);
    rubik_cancel_token_cancel(nullptr);
    rubik_cancel_token_destroy(nullptr);
}

TEST_CASE("api solve: cancelling from another thread stops a long search") {
    rubik_cancel_token *token = rubik_cancel_token_create();
    const std::string start = play(kSolved, parse(kSuperflip));
    rubik_solve_request request = request_for(start, 60000, 19);  // never succeeds; would run 60 s
    request.cancel = token;
    const auto begin = std::chrono::steady_clock::now();
    std::thread canceller([token] {
        std::this_thread::sleep_for(std::chrono::milliseconds(50));
        rubik_cancel_token_cancel(token);
    });
    const rubik_solve_result r = solve(request);
    canceller.join();
    CHECK_EQ(r.outcome, RUBIK_SOLVE_CANCELLED);
    CHECK(std::chrono::steady_clock::now() - begin < std::chrono::seconds(10));
    rubik_cancel_token_destroy(token);
}

TEST_CASE("api solve: tables unavailable, then prepare repairs them") {
    rubik::solver_testing::fail_next_table_build();
    const std::string start = play(kSolved, parse("R U"));
    CHECK_EQ(solve(request_for(start)).outcome, RUBIK_SOLVE_TABLES_UNAVAILABLE);

    rubik::solver_testing::fail_next_table_build();
    int32_t ready = -1;
    CHECK_EQ(rubik_prepare_solver(0, &ready), RUBIK_STATUS_OK);
    CHECK_EQ(ready, 0);
    CHECK_EQ(rubik_prepare_solver(0, &ready), RUBIK_STATUS_OK);
    CHECK_EQ(ready, 1);
    CHECK_EQ(solve(request_for(start)).outcome, RUBIK_SOLVE_OK);

    rubik::solver_testing::corrupt_next_table_build();
    CHECK_EQ(rubik_prepare_solver(0, &ready), RUBIK_STATUS_OK);
    CHECK_EQ(ready, 0);
    CHECK_EQ(rubik_prepare_solver(1, &ready), RUBIK_STATUS_OK);
    CHECK_EQ(ready, 1);
    CHECK_EQ(rubik_prepare_solver(1, nullptr), RUBIK_STATUS_INVALID_ARGUMENT);
}

TEST_CASE("api solve: a solution failing replay is an internal error with no moves") {
    rubik::solver_testing::corrupt_next_solution();
    const std::string start = play(kSolved, parse("R U F"));
    const rubik_solve_result r = solve(request_for(start));
    CHECK_EQ(r.outcome, RUBIK_SOLVE_INTERNAL_ERROR);
    CHECK_EQ(r.move_count, 0u);
}

TEST_CASE("api solve: fallback length range") {
    rubik_solve_result result;
    rubik_solve_request request = request_for(kSolved);
    request.fallback_length = -1;
    CHECK_EQ(rubik_solve(&request, &result), RUBIK_STATUS_INVALID_ARGUMENT);
    request.fallback_length = RUBIK_MAX_SOLUTION_MOVES + 1;
    CHECK_EQ(rubik_solve(&request, &result), RUBIK_STATUS_INVALID_ARGUMENT);
    request.fallback_length = 21;  // not longer than max_length: unused
    CHECK_EQ(rubik_solve(&request, &result), RUBIK_STATUS_OK);
    CHECK_EQ(result.outcome, RUBIK_SOLVE_OK);
}
