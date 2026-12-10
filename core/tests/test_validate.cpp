#include <fstream>
#include <random>
#include <sstream>
#include <string>
#include <vector>

#include "check.h"
#include "cube_model.h"
#include "rubik/rubik.h"

namespace {

const std::string kSolved = "UUUUUUUUURRRRRRRRRFFFFFFFFFDDDDDDDDDLLLLLLLLLBBBBBBBBB";

rubik_validation run(const std::string &facelets, rubik_status *status = nullptr) {
    rubik_validation v;
    const rubik_status s = rubik_validate(facelets.data(), facelets.size(), &v);
    if (status) *status = s;
    return v;
}

std::vector<int> positions(const rubik_failure &f) {
    return std::vector<int>(f.positions, f.positions + f.position_count);
}

std::string str(const std::vector<int> &v) {
    std::string s;
    for (int x : v) s += std::to_string(x) + " ";
    return s;
}

}  // namespace

const char *kind_name(rubik_failure_kind kind) {
    switch (kind) {
        case RUBIK_FAILURE_WRONG_LENGTH: return "wrong_length";
        case RUBIK_FAILURE_UNKNOWN_STICKER: return "unknown_sticker";
        case RUBIK_FAILURE_WRONG_CENTER: return "wrong_center";
        case RUBIK_FAILURE_COLOR_COUNT: return "color_count";
        case RUBIK_FAILURE_UNKNOWN_PIECE: return "unknown_piece";
        case RUBIK_FAILURE_DUPLICATE_PIECE: return "duplicate_piece";
        case RUBIK_FAILURE_EDGE_FLIP: return "edge_flip";
        case RUBIK_FAILURE_CORNER_TWIST: return "corner_twist";
        case RUBIK_FAILURE_PARITY: return "parity";
        default: return "?";
    }
}

std::string kinds(const rubik_validation &v) {
    std::string s;
    for (uint32_t i = 0; i < v.failure_count; ++i) s += std::string(i ? "," : "") + kind_name(v.failures[i].kind);
    return s;
}

rubik::CubieCube cubies_of(const rubik_validation &v) {
    rubik::CubieCube c;
    for (size_t i = 0; i < 8; ++i) {
        c.cp[i] = v.cubies.cp[i];
        c.co[i] = v.cubies.co[i];
    }
    for (size_t i = 0; i < 12; ++i) {
        c.ep[i] = v.cubies.ep[i];
        c.eo[i] = v.cubies.eo[i];
    }
    return c;
}

TEST_CASE("validate: solved is valid and returns the solved cubies") {
    rubik_status status;
    const rubik_validation v = run(kSolved, &status);
    CHECK_EQ(status, RUBIK_STATUS_OK);
    CHECK_EQ(v.failure_count, 0u);
    CHECK(cubies_of(v) == rubik::CubieCube::solved());
}

TEST_CASE("validate: every oracle validation fixture gives the expected kinds in order") {
    std::ifstream in(std::string(RUBIK_SPEC_DIR) + "/fixtures/validation.txt");
    std::string line;
    int cases = 0, valid = 0;
    while (std::getline(in, line)) {
        if (line.empty() || line[0] == '#') continue;
        std::vector<std::string> f;
        std::stringstream ss(line);
        std::string field;
        while (std::getline(ss, field, '\t')) f.push_back(field);
        if (f.size() == 2) f.emplace_back();  // valid: empty kinds
        CHECK_EQ(f.size(), 3u);
        if (f.size() != 3) continue;
        rubik_status status;
        const rubik_validation v = run(f[1], &status);
        CHECK_EQ(status, RUBIK_STATUS_OK);
        CHECK_EQ(f[0] + ": " + kinds(v), f[0] + ": " + f[2]);
        if (f[2].empty()) {
            ++valid;
            CHECK_EQ(rubik::to_string(rubik::to_facelets(cubies_of(v))), f[1]);
        }
        ++cases;
    }
    CHECK(cases >= 35);
    CHECK(valid >= 12);
}

TEST_CASE("validate: a reflected corner is an unknown piece at that corner's facelets") {
    std::string s = kSolved;
    std::swap(s[9], s[20]);  // URF: R1 and F3
    const rubik_validation v = run(s);
    CHECK_EQ(kinds(v), std::string("unknown_piece"));
    CHECK_EQ(str(positions(v.failures[0])), str({8, 9, 20}));
}

TEST_CASE("validate: duplicated pieces point at every copy") {
    std::string s = kSolved;
    std::swap(s[5], s[30]);  // U of UR <-> D of DL: DR and UL now appear twice each
    const rubik_validation v = run(s);
    CHECK_EQ(kinds(v), std::string("duplicate_piece,duplicate_piece"));
    CHECK_EQ(static_cast<int>(v.failures[0].count), 2);
    CHECK_EQ(str(positions(v.failures[0])), str({3, 37, 30, 43}));   // UL at UL and DL
    CHECK_EQ(str(positions(v.failures[1])), str({5, 10, 32, 16}));   // DR at UR and DR
}

TEST_CASE("validate: an unknown edge is reported with its two facelets") {
    std::string s = kSolved;
    std::swap(s[10], s[28]);  // R of UR <-> D of DF: UR shows U,D; DF shows R,F (FR again)
    const rubik_validation v = run(s);
    CHECK_EQ(kinds(v), std::string("unknown_piece,duplicate_piece"));
    CHECK_EQ(str(positions(v.failures[0])), str({5, 10}));
    CHECK_EQ(str(positions(v.failures[1])), str({28, 25, 23, 12}));
}

TEST_CASE("validate: orientation and parity failures carry no positions") {
    std::string twisted = kSolved;
    // URF twisted clockwise: U sticker moves from slot 0 to slot 1.
    twisted[8] = 'F';
    twisted[9] = 'U';
    twisted[20] = 'R';
    rubik_validation v = run(twisted);
    CHECK_EQ(kinds(v), std::string("corner_twist"));
    CHECK_EQ(static_cast<int>(v.failures[0].position_count), 0);
    CHECK(v.failures[0].count == 1 || v.failures[0].count == 2);

    std::string swapped = kSolved;
    std::swap(swapped[5], swapped[7]);    // UR <-> UF, U stickers
    std::swap(swapped[10], swapped[19]);  // and R <-> F stickers
    v = run(swapped);
    CHECK_EQ(kinds(v), std::string("parity"));
    CHECK_EQ(static_cast<int>(v.failures[0].position_count), 0);
}

TEST_CASE("validate: random solvable states are valid, broken ones fail the right step") {
    std::mt19937 rng(20261211);
    for (int n = 0; n < 2000; ++n) {
        rubik::CubieCube c = rubik::CubieCube::solved();
        for (size_t i = 7; i > 0; --i) std::swap(c.cp[i], c.cp[rng() % (i + 1)]);
        for (size_t i = 11; i > 0; --i) std::swap(c.ep[i], c.ep[rng() % (i + 1)]);
        for (auto &o : c.co) o = static_cast<uint8_t>(rng() % 3);
        for (auto &o : c.eo) o = static_cast<uint8_t>(rng() % 2);
        std::string expected;
        if (rubik::flip_sum(c)) expected = "edge_flip";
        if (rubik::twist_sum(c)) expected += expected.empty() ? "corner_twist" : ",corner_twist";
        if (expected.empty() && rubik::corner_parity(c) != rubik::edge_parity(c)) expected = "parity";
        const rubik_validation v = run(rubik::to_string(rubik::to_facelets(c)));
        CHECK_EQ(kinds(v), expected);
        if (expected.empty()) CHECK(cubies_of(v) == c);
    }
}

TEST_CASE("validate: wrong length reports the length and no positions") {
    rubik_status status;
    const rubik_validation v = run(kSolved.substr(0, 53), &status);
    CHECK_EQ(status, RUBIK_STATUS_OK);
    CHECK_EQ(v.failure_count, 1u);
    CHECK_EQ(v.failures[0].kind, RUBIK_FAILURE_WRONG_LENGTH);
    CHECK_EQ(static_cast<int>(v.failures[0].count), 53);
    CHECK_EQ(static_cast<int>(v.failures[0].position_count), 0);
}

TEST_CASE("validate: unknown stickers are reported with their positions") {
    std::string s = kSolved;
    s[0] = 'X';
    s[20] = 'w';
    const rubik_validation v = run(s);
    CHECK(v.failure_count >= 1u);
    CHECK_EQ(v.failures[0].kind, RUBIK_FAILURE_UNKNOWN_STICKER);
    CHECK_EQ(str(positions(v.failures[0])), str({0, 20}));
}

TEST_CASE("validate: a wrong centre names the expected letter and its position") {
    std::string s = kSolved;
    s[13] = 'F';  // R centre
    s[22] = 'R';  // F centre
    const rubik_validation v = run(s);
    CHECK_EQ(v.failure_count, 2u);
    CHECK_EQ(v.failures[0].kind, RUBIK_FAILURE_WRONG_CENTER);
    CHECK_EQ(v.failures[0].symbol, static_cast<uint8_t>('R'));
    CHECK_EQ(str(positions(v.failures[0])), str({13}));
    CHECK_EQ(v.failures[1].symbol, static_cast<uint8_t>('F'));
}

TEST_CASE("validate: colour counts report the colour, the count, and over-count positions") {
    std::string s = kSolved;
    s[0] = 'R';  // ten R, eight U
    rubik_status status;
    const rubik_validation v = run(s, &status);
    CHECK_EQ(status, RUBIK_STATUS_OK);
    CHECK_EQ(v.failure_count, 2u);
    CHECK_EQ(v.failures[0].kind, RUBIK_FAILURE_COLOR_COUNT);
    CHECK_EQ(v.failures[0].symbol, static_cast<uint8_t>('U'));
    CHECK_EQ(static_cast<int>(v.failures[0].count), 8);
    CHECK_EQ(static_cast<int>(v.failures[0].position_count), 0);
    CHECK_EQ(v.failures[1].symbol, static_cast<uint8_t>('R'));
    CHECK_EQ(static_cast<int>(v.failures[1].count), 10);
    CHECK_EQ(str(positions(v.failures[1])), str({0, 9, 10, 11, 12, 13, 14, 15, 16, 17}));
}

TEST_CASE("validate: worst step-1 input fits in the result without truncation") {
    // 1 unknown-sticker failure (all 54 positions) + 6 wrong centres + 6 colour counts = 13,
    // below RUBIK_MAX_FAILURES.
    const rubik_validation v = run(std::string(54, '?'));
    CHECK_EQ(v.failure_count, 13u);
    CHECK_EQ(v.truncated, 0u);
    CHECK_EQ(static_cast<int>(v.failures[0].position_count), 54);
}

TEST_CASE("validate: null arguments are rejected without touching the result") {
    rubik_validation v;
    v.failure_count = 99;
    CHECK_EQ(rubik_validate(nullptr, 54, &v), RUBIK_STATUS_INVALID_ARGUMENT);
    CHECK_EQ(v.failure_count, 99u);
    CHECK_EQ(rubik_validate(kSolved.data(), 54, nullptr), RUBIK_STATUS_INVALID_ARGUMENT);
}
