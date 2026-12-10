// Solver table integrity (S1-06, TDD §7.3 "Tables"): a missing or corrupt build surfaces the
// recoverable tables_unavailable outcome, and building again repairs it.
#include <random>
#include <string>

#include "check.h"
#include "solver.h"
#include "solver_min2phase.h"
#include "solver_table_check.h"

namespace {

using rubik::CubieCube;
using rubik::SolveOutcome;
using rubik::SolveRequest;

SolveRequest scrambled() {
    CubieCube c = CubieCube::solved();
    std::mt19937 rng(42);
    for (int i = 0; i < 25; ++i) c = rubik::apply_move(c, rubik::move_from_index(static_cast<int>(rng() % 18)));
    SolveRequest r;
    r.start = c;
    r.budget = std::chrono::seconds(10);
    return r;
}

std::string name(SolveOutcome outcome) { return rubik::outcome_name(outcome); }

}  // namespace

TEST_CASE("solver tables: a fresh build passes bounds and matches the pinned checksum") {
    const rubik::SolverTableInfo info = rubik::solver_table_info();
    CHECK(info.built);
    CHECK(info.bounds_ok);
    CHECK_EQ(info.checksum, info.expected_checksum);
    CHECK_EQ(info.format_version, 1);
    CHECK(std::string(info.generator).find("56ce7d4f") != std::string::npos);
}

TEST_CASE("solver tables: two builds are identical") {
    const auto a = rubik::min2phase::build_tables();
    const auto b = rubik::min2phase::build_tables();
    CHECK_EQ(rubik::min2phase::table_checksum(*a), rubik::min2phase::table_checksum(*b));
}

TEST_CASE("solver tables: every single-value change is caught") {
    auto t = rubik::min2phase::build_tables();
    CHECK(rubik::min2phase::verify_tables(*t));
    t->ccomb_eperm_prun[100] ^= 1u;
    CHECK(!rubik::min2phase::verify_tables(*t));
    t->ccomb_eperm_prun[100] ^= 1u;
    t->eperm_raw2sym[40319] ^= 0x100u;
    CHECK(!rubik::min2phase::verify_tables(*t));
    t->eperm_raw2sym[40319] ^= 0x100u;
    t->symurf.ea[3] ^= 1u;
    CHECK(!rubik::min2phase::verify_tables(*t));
    t->symurf.ea[3] ^= 1u;
    CHECK(rubik::min2phase::verify_tables(*t));
}

TEST_CASE("solver tables: out-of-range coordinates fail the bounds check") {
    auto t = rubik::min2phase::build_tables();
    t->flip_sym2raw[5] = static_cast<uint16_t>(rubik::min2phase::N_FLIP);
    CHECK(!rubik::min2phase::table_bounds_ok(*t));
}

TEST_CASE("solver tables: a corrupt build gives tables_unavailable, and the next solve repairs it") {
    rubik::solver_testing::corrupt_next_table_build();
    const auto failed = rubik::solve(scrambled());
    CHECK_EQ(name(failed.outcome), std::string("tables_unavailable"));
    CHECK(failed.moves.empty());
    const auto repaired = rubik::solve(scrambled());
    CHECK_EQ(name(repaired.outcome), std::string("ok"));
    CHECK(!repaired.moves.empty());
}

TEST_CASE("solver tables: a missing build gives tables_unavailable from prepare and solve") {
    rubik::solver_testing::fail_next_table_build();
    CHECK(!rubik::prepare_solver_tables());
    CHECK(rubik::prepare_solver_tables());  // not cached: the next attempt builds again
    rubik::solver_testing::fail_next_table_build();
    CHECK_EQ(name(rubik::solve(scrambled()).outcome), std::string("tables_unavailable"));
    CHECK_EQ(name(rubik::solve(scrambled()).outcome), std::string("ok"));
}

TEST_CASE("solver tables: explicit repair rebuilds and verifies") {
    rubik::solver_testing::corrupt_next_table_build();
    CHECK(!rubik::repair_solver_tables());
    CHECK(rubik::repair_solver_tables());
    CHECK_EQ(name(rubik::solve(scrambled()).outcome), std::string("ok"));
}

TEST_CASE("solver tables: the solved state needs no tables") {
    rubik::solver_testing::fail_next_table_build();
    SolveRequest r;
    r.start = CubieCube::solved();
    CHECK_EQ(name(rubik::solve(r).outcome), std::string("ok"));
    CHECK(!rubik::prepare_solver_tables());  // the pending "missing" build was not used up
    CHECK(rubik::prepare_solver_tables());
}
