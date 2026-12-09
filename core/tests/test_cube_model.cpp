// Facelet and cubie models (S1-01, TDD §6): golden fixtures from the oracle, and round trips
// on random states.
#include <cstdint>
#include <fstream>
#include <ostream>
#include <random>
#include <sstream>
#include <string>
#include <vector>

#include "check.h"
#include "cube_model.h"

namespace rubik {

// Lets CHECK_EQ print cubie states.
std::ostream &operator<<(std::ostream &os, const CubieCube &c) {
    auto list = [&os](const auto &values) {
        for (size_t i = 0; i < values.size(); ++i) os << (i ? "," : "") << static_cast<int>(values[i]);
    };
    os << "cp=";
    list(c.cp);
    os << " co=";
    list(c.co);
    os << " ep=";
    list(c.ep);
    os << " eo=";
    list(c.eo);
    return os;
}

}  // namespace rubik

namespace {

using rubik::CubieCube;
using rubik::Facelets;

const std::string kSolved = "UUUUUUUUURRRRRRRRRFFFFFFFFFDDDDDDDDDLLLLLLLLLBBBBBBBBB";

Facelets facelets(const std::string &text) { return *rubik::facelets_from_string(text); }

std::vector<std::vector<std::string>> read_fixture(const std::string &name) {
    std::ifstream in(std::string(RUBIK_SPEC_DIR) + "/fixtures/" + name);
    std::vector<std::vector<std::string>> rows;
    std::string line;
    while (std::getline(in, line)) {
        if (line.empty() || line[0] == '#') continue;
        std::vector<std::string> fields;
        std::stringstream ss(line);
        std::string field;
        while (std::getline(ss, field, '\t')) fields.push_back(field);
        if (!line.empty() && line.back() == '\t') fields.emplace_back();
        rows.push_back(fields);
    }
    return rows;
}

template <size_t N>
std::array<uint8_t, N> parse_list(const std::string &text) {
    std::array<uint8_t, N> out{};
    std::stringstream ss(text);
    std::string item;
    size_t i = 0;
    while (std::getline(ss, item, ',') && i < N) out[i++] = static_cast<uint8_t>(std::stoi(item));
    return out;
}

// Deterministic across standard libraries (std::shuffle and distributions are not).
class Rng {
public:
    explicit Rng(uint32_t seed) : engine_(seed) {}
    uint32_t below(uint32_t n) { return static_cast<uint32_t>(engine_() % n); }

    template <size_t N>
    void shuffle(std::array<uint8_t, N> &a) {
        for (size_t i = N - 1; i > 0; --i) std::swap(a[i], a[below(static_cast<uint32_t>(i + 1))]);
    }

private:
    std::mt19937 engine_;
};

template <size_t N>
int parity(const std::array<uint8_t, N> &perm) {
    int inversions = 0;
    for (size_t i = 0; i < N; ++i)
        for (size_t j = i + 1; j < N; ++j) inversions += perm[i] > perm[j];
    return inversions % 2;
}

// Any permutation and orientation, reachable or not.
CubieCube random_state(Rng &rng) {
    CubieCube c = CubieCube::solved();
    rng.shuffle(c.cp);
    rng.shuffle(c.ep);
    for (auto &o : c.co) o = static_cast<uint8_t>(rng.below(3));
    for (auto &o : c.eo) o = static_cast<uint8_t>(rng.below(2));
    return c;
}

// A reachable state: equal permutation parities, twist sum 0 mod 3, flip sum even.
CubieCube random_legal_state(Rng &rng) {
    CubieCube c = random_state(rng);
    if (parity(c.cp) != parity(c.ep)) std::swap(c.ep[0], c.ep[1]);
    int twist = 0;
    for (size_t i = 0; i + 1 < c.co.size(); ++i) twist += c.co[i];
    c.co.back() = static_cast<uint8_t>((3 - twist % 3) % 3);
    int flip = 0;
    for (size_t i = 0; i + 1 < c.eo.size(); ++i) flip += c.eo[i];
    c.eo.back() = static_cast<uint8_t>(flip % 2);
    return c;
}

bool has_canonical_centres_and_counts(const Facelets &f) {
    for (size_t face = 0; face < 6; ++face) {
        if (f[9 * face + 4] != rubik::kFaceLetters[face]) return false;
        int count = 0;
        for (char c : f) count += c == rubik::kFaceLetters[face];
        if (count != 9) return false;
    }
    return true;
}

}  // namespace

TEST_CASE("cube model: solved converts both ways") {
    CHECK_EQ(rubik::to_string(rubik::to_facelets(CubieCube::solved())), kSolved);
    const auto c = rubik::to_cubies(facelets(kSolved));
    CHECK(c.has_value());
    if (c) CHECK_EQ(*c, CubieCube::solved());
}

TEST_CASE("cube model: TDD §6 golden U fixture") {
    // U cycles the four U-layer positions: URF receives UBR, UFL receives URF, and so on.
    CubieCube u = CubieCube::solved();
    u.cp = {rubik::UBR, rubik::URF, rubik::UFL, rubik::ULB, rubik::DFR, rubik::DLF, rubik::DBL, rubik::DRB};
    u.ep = {rubik::UB, rubik::UR, rubik::UF, rubik::UL, rubik::DR, rubik::DF,
            rubik::DL, rubik::DB, rubik::FR, rubik::FL, rubik::BL, rubik::BR};
    const std::string golden = "UUUUUUUUUBBBRRRRRRRRRFFFFFFDDDDDDDDDFFFLLLLLLLLLBBBBBB";
    CHECK_EQ(rubik::to_string(rubik::to_facelets(u)), golden);
    const auto c = rubik::to_cubies(facelets(golden));
    CHECK(c.has_value());
    if (c) CHECK_EQ(*c, u);
}

TEST_CASE("cube model: agrees with every oracle cubie fixture") {
    const auto rows = read_fixture("cubies.txt");
    CHECK(rows.size() >= 54u);  // solved, 18 moves, 5 sequences, 30 scrambles
    for (const auto &row : rows) {
        CHECK_EQ(row.size(), 6u);
        if (row.size() != 6) continue;
        CubieCube expected;
        expected.cp = parse_list<8>(row[2]);
        expected.co = parse_list<8>(row[3]);
        expected.ep = parse_list<12>(row[4]);
        expected.eo = parse_list<12>(row[5]);
        const auto c = rubik::to_cubies(facelets(row[1]));
        CHECK(c.has_value());
        if (c) CHECK_EQ(*c, expected);
        CHECK_EQ(rubik::to_string(rubik::to_facelets(expected)), row[1]);
    }
}

TEST_CASE("cube model: every move fixture round-trips through cubies") {
    const auto rows = read_fixture("moves.txt");
    CHECK(rows.size() >= 23u);
    for (const auto &row : rows) {
        const auto c = rubik::to_cubies(facelets(row[1]));
        CHECK(c.has_value());
        if (c) CHECK_EQ(rubik::to_string(rubik::to_facelets(*c)), row[1]);
    }
}

TEST_CASE("cube model: round trips on 10,000 random legal states") {
    Rng rng(20261210);
    for (int n = 0; n < 10000; ++n) {
        const CubieCube cube = random_legal_state(rng);
        const Facelets f = rubik::to_facelets(cube);
        CHECK(has_canonical_centres_and_counts(f));
        const auto back = rubik::to_cubies(f);
        CHECK(back.has_value());
        if (back) {
            CHECK_EQ(*back, cube);
            CHECK_EQ(rubik::to_string(rubik::to_facelets(*back)), rubik::to_string(f));
        }
    }
}

TEST_CASE("cube model: conversion does not depend on reachability") {
    Rng rng(7);
    for (int n = 0; n < 10000; ++n) {
        const CubieCube cube = random_state(rng);
        const auto back = rubik::to_cubies(rubik::to_facelets(cube));
        CHECK(back.has_value());
        if (back) CHECK_EQ(*back, cube);
    }
}

TEST_CASE("cube model: a twisted corner and a flipped edge are read with their orientation") {
    Facelets f = facelets(kSolved);
    // URF slots are U9 R1 F3: put its U sticker in slot 1.
    f[rubik::kCornerFacelets[rubik::URF][0]] = 'F';
    f[rubik::kCornerFacelets[rubik::URF][1]] = 'U';
    f[rubik::kCornerFacelets[rubik::URF][2]] = 'R';
    std::swap(f[rubik::kEdgeFacelets[rubik::UF][0]], f[rubik::kEdgeFacelets[rubik::UF][1]]);
    const rubik::PieceReading r = rubik::read_pieces(f);
    CHECK_EQ(static_cast<int>(r.corner[rubik::URF]), static_cast<int>(rubik::URF));
    CHECK_EQ(static_cast<int>(r.co[rubik::URF]), 1);
    CHECK_EQ(static_cast<int>(r.edge[rubik::UF]), static_cast<int>(rubik::UF));
    CHECK_EQ(static_cast<int>(r.eo[rubik::UF]), 1);
}

TEST_CASE("cube model: pieces that fit no legal piece are marked") {
    Facelets f = facelets(kSolved);
    // Reflected corner: URF's colours with R and F swapped.
    std::swap(f[rubik::kCornerFacelets[rubik::URF][1]], f[rubik::kCornerFacelets[rubik::URF][2]]);
    // Edge with colours L and R, which no edge has.
    f[rubik::kEdgeFacelets[rubik::UR][0]] = 'L';
    // Corner with two U/D stickers.
    f[rubik::kCornerFacelets[rubik::DFR][1]] = 'U';
    const rubik::PieceReading r = rubik::read_pieces(f);
    CHECK_EQ(static_cast<int>(r.corner[rubik::URF]), static_cast<int>(rubik::kNoPiece));
    CHECK_EQ(static_cast<int>(r.edge[rubik::UR]), static_cast<int>(rubik::kNoPiece));
    CHECK_EQ(static_cast<int>(r.corner[rubik::DFR]), static_cast<int>(rubik::kNoPiece));
    CHECK_EQ(static_cast<int>(r.corner[rubik::UFL]), static_cast<int>(rubik::UFL));
    CHECK(!rubik::to_cubies(f).has_value());
}

TEST_CASE("cube model: a duplicated piece gives no cubie state") {
    // Copy the UR edge's stickers onto UF: two UR edges, no UF edge.
    Facelets f = facelets(kSolved);
    f[rubik::kEdgeFacelets[rubik::UF][0]] = 'U';
    f[rubik::kEdgeFacelets[rubik::UF][1]] = 'R';
    const rubik::PieceReading r = rubik::read_pieces(f);
    CHECK_EQ(static_cast<int>(r.edge[rubik::UF]), static_cast<int>(rubik::UR));
    CHECK(!rubik::to_cubies(f).has_value());
}

TEST_CASE("cube model: facelet text must be 54 characters") {
    CHECK(!rubik::facelets_from_string(kSolved.substr(0, 53)).has_value());
    CHECK(!rubik::facelets_from_string(kSolved + "U").has_value());
    CHECK(rubik::facelets_from_string(kSolved).has_value());
}
