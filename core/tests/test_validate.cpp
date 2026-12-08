#include <string>
#include <vector>

#include "check.h"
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

TEST_CASE("validate: step-1-clean input is not reported valid while steps 2-4 are missing") {
    rubik_status status;
    const rubik_validation v = run(kSolved, &status);
    CHECK_EQ(status, RUBIK_STATUS_NOT_IMPLEMENTED);
    CHECK_EQ(v.failure_count, 0u);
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
    // below RUBIK_MAX_FAILURES. Truncation becomes reachable with steps 2-4 (S1-03).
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
