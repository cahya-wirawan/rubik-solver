// Move model (S1-02, TDD §6, §11): all 18 moves and the sequences against the oracle's golden
// fixtures, identities, and invariants. The full oracle comparison on 200 random states runs
// in CI (scripts/compare_core_oracle.py).
#include <fstream>
#include <random>
#include <sstream>
#include <string>
#include <vector>

#include "check.h"
#include "cube_model.h"
#include "moves.h"

namespace {

using rubik::CubieCube;
using rubik::Move;

std::string facelets_of(const CubieCube &c) { return rubik::to_string(rubik::to_facelets(c)); }

std::string str(const CubieCube &c) {
    std::string s = facelets_of(c);
    return s;
}

std::vector<Move> moves(const std::string &text) {
    std::vector<Move> out;
    std::stringstream ss(text);
    std::string token;
    while (ss >> token) {
        const auto m = rubik::move_from_token(token);
        CHECK(m.has_value());
        if (m) out.push_back(*m);
    }
    return out;
}

CubieCube play(CubieCube c, const std::vector<Move> &seq) {
    for (const Move &m : seq) c = rubik::apply_move(c, m);
    return c;
}

CubieCube play(const std::string &text) { return play(CubieCube::solved(), moves(text)); }

std::vector<std::pair<std::string, std::string>> fixture(const std::string &name) {
    std::ifstream in(std::string(RUBIK_SPEC_DIR) + "/fixtures/" + name);
    std::vector<std::pair<std::string, std::string>> rows;
    std::string line;
    while (std::getline(in, line)) {
        if (line.empty() || line[0] == '#') continue;
        const size_t tab = line.find('\t');
        const size_t tab2 = line.find('\t', tab + 1);
        rows.emplace_back(line.substr(0, tab), line.substr(tab + 1, tab2 == std::string::npos ? std::string::npos : tab2 - tab - 1));
    }
    return rows;
}

CubieCube random_scramble(std::mt19937 &rng, int length) {
    CubieCube c = CubieCube::solved();
    for (int i = 0; i < length; ++i) c = rubik::apply_move(c, rubik::move_from_index(static_cast<int>(rng() % 18)));
    return c;
}

template <size_t N>
int parity(const std::array<uint8_t, N> &perm) {
    int inversions = 0;
    for (size_t i = 0; i < N; ++i)
        for (size_t j = i + 1; j < N; ++j) inversions += perm[i] > perm[j];
    return inversions % 2;
}

}  // namespace

TEST_CASE("moves: TDD §6 golden U fixture") {
    CHECK_EQ(facelets_of(play("U")), std::string("UUUUUUUUUBBBRRRRRRRRRFFFFFFDDDDDDDDDFFFLLLLLLLLLBBBBBB"));
}

TEST_CASE("moves: all 18 moves and every sequence match the oracle's move fixtures") {
    const auto rows = fixture("moves.txt");
    CHECK(rows.size() >= 23u);
    for (const auto &[seq, expected] : rows) CHECK_EQ(facelets_of(play(seq)) + "  " + seq, expected + "  " + seq);
}

TEST_CASE("moves: every cubie fixture sequence gives the oracle's facelets") {
    const auto rows = fixture("cubies.txt");
    CHECK(rows.size() >= 54u);
    for (const auto &[seq, expected] : rows) CHECK_EQ(facelets_of(play(seq)) + "  " + seq, expected + "  " + seq);
}

TEST_CASE("moves: four quarter-turns are the identity, from random states") {
    std::mt19937 rng(1);
    for (int n = 0; n < 50; ++n) {
        const CubieCube start = random_scramble(rng, 30);
        for (uint8_t face = 0; face < rubik::kFaceCount; ++face) {
            CubieCube c = start;
            for (int i = 0; i < 4; ++i) c = rubik::apply_move(c, Move{face, 1});
            CHECK(c == start);
        }
    }
}

TEST_CASE("moves: each move followed by its inverse is the identity") {
    std::mt19937 rng(2);
    for (int n = 0; n < 50; ++n) {
        const CubieCube start = random_scramble(rng, 30);
        for (int i = 0; i < rubik::kMoveCount; ++i) {
            const Move m = rubik::move_from_index(i);
            CHECK(rubik::apply_move(rubik::apply_move(start, m), rubik::inverse(m)) == start);
        }
    }
}

TEST_CASE("moves: double and prime equal repeated quarter-turns") {
    for (uint8_t face = 0; face < rubik::kFaceCount; ++face) {
        const Move q{face, 1};
        const CubieCube once = rubik::apply_move(CubieCube::solved(), q);
        CHECK(rubik::apply_move(CubieCube::solved(), Move{face, 2}) == rubik::apply_move(once, q));
        CHECK(rubik::apply_move(CubieCube::solved(), Move{face, 3}) ==
              rubik::apply_move(rubik::apply_move(once, q), q));
    }
}

TEST_CASE("moves: opposite faces commute, adjacent faces do not") {
    CHECK(str(play("U D")) == str(play("D U")));
    CHECK(str(play("R L")) == str(play("L R")));
    CHECK(str(play("F B")) == str(play("B F")));
    CHECK(str(play("R U")) != str(play("U R")));
}

TEST_CASE("moves: sexy move has order six and the superflip has order two") {
    std::string six;
    for (int i = 0; i < 6; ++i) six += "R U R' U' ";
    CHECK(play(six) == CubieCube::solved());
    const std::string superflip = "U R2 F B R B2 R U2 L B2 R U' D' R2 F R' L B2 U2 F2";
    CHECK(play(superflip + " " + superflip) == CubieCube::solved());
}

TEST_CASE("moves: a random sequence followed by its reversed inverse returns") {
    std::mt19937 rng(7);
    for (int n = 0; n < 200; ++n) {
        std::vector<Move> seq;
        for (int i = 0; i < 25; ++i) seq.push_back(rubik::move_from_index(static_cast<int>(rng() % 18)));
        CubieCube c = play(CubieCube::solved(), seq);
        for (auto it = seq.rbegin(); it != seq.rend(); ++it) c = rubik::apply_move(c, rubik::inverse(*it));
        CHECK(c == CubieCube::solved());
    }
}

TEST_CASE("moves: multiply and inverse are a group action") {
    std::mt19937 rng(11);
    for (int n = 0; n < 200; ++n) {
        const CubieCube a = random_scramble(rng, 20);
        const CubieCube b = random_scramble(rng, 20);
        const CubieCube c = random_scramble(rng, 20);
        CHECK(rubik::multiply(a, rubik::inverse(a)) == CubieCube::solved());
        CHECK(rubik::multiply(rubik::inverse(a), a) == CubieCube::solved());
        CHECK(rubik::multiply(rubik::multiply(a, b), c) == rubik::multiply(a, rubik::multiply(b, c)));
        const Move m = rubik::move_from_index(n % 18);
        CHECK(rubik::apply_move(a, m) == rubik::multiply(a, rubik::apply_move(CubieCube::solved(), m)));
    }
}

TEST_CASE("moves: moves keep twist, flip, and parity invariants") {
    std::mt19937 rng(13);
    for (int n = 0; n < 500; ++n) {
        const CubieCube c = random_scramble(rng, 1 + n % 40);
        int twist = 0, flip = 0;
        for (auto o : c.co) twist += o;
        for (auto o : c.eo) flip += o;
        CHECK_EQ(twist % 3, 0);
        CHECK_EQ(flip % 2, 0);
        CHECK_EQ(parity(c.cp), parity(c.ep));
    }
}

TEST_CASE("moves: names, tokens, and indices round-trip for all 18 moves") {
    const char *names[] = {"U", "U2", "U'", "R", "R2", "R'", "F", "F2", "F'",
                           "D", "D2", "D'", "L", "L2", "L'", "B", "B2", "B'"};
    for (int i = 0; i < rubik::kMoveCount; ++i) {
        const Move m = rubik::move_from_index(i);
        CHECK_EQ(rubik::move_index(m), i);
        CHECK_EQ(rubik::move_name(m), std::string(names[i]));
        const auto parsed = rubik::move_from_token(names[i]);
        CHECK(parsed.has_value() && *parsed == m);
        CHECK(rubik::inverse(rubik::inverse(m)) == m);
    }
    for (const char *bad : {"", "r", "X", "R3", "Rw", "R2'", "RU", "M", "x", "R''"}) {
        CHECK(!rubik::move_from_token(bad).has_value());
    }
}
