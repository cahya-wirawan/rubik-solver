// Notation grammar version 1 (S1-04): the spec's accept and reject table through the C API.
#include <fstream>
#include <sstream>
#include <string>
#include <vector>

#include "check.h"
#include "notation.h"
#include "rubik/rubik.h"

namespace {

std::string unescape(const std::string &text) {
    std::string out;
    for (size_t i = 0; i < text.size(); ++i) {
        if (text[i] == '\\' && i + 1 < text.size()) {
            const char c = text[++i];
            out += c == 'n' ? '\n' : c == 't' ? '\t' : c == 'r' ? '\r' : c;
        } else {
            out += text[i];
        }
    }
    return out;
}

const char *reason_name(rubik_parse_error e) {
    switch (e) {
        case RUBIK_PARSE_OK: return "ok";
        case RUBIK_PARSE_UNKNOWN_TOKEN: return "unknown_token";
        case RUBIK_PARSE_INVALID_TURN: return "invalid_turn";
        case RUBIK_PARSE_WIDE_MOVE: return "wide_move";
        case RUBIK_PARSE_SLICE_MOVE: return "slice_move";
        case RUBIK_PARSE_ROTATION: return "rotation";
        case RUBIK_PARSE_TOO_MANY_TOKENS: return "too_many_tokens";
        default: return "?";
    }
}

rubik_parse_result parse(const std::string &text, rubik_status *status = nullptr) {
    static rubik_parse_result r;  // large; keep it off the stack
    const rubik_status s = rubik_parse_moves(text.data(), text.size(), RUBIK_NOTATION_GRAMMAR_VERSION, &r);
    if (status) *status = s;
    return r;
}

std::string moves_text(const rubik_parse_result &r) {
    std::vector<rubik::Move> moves;
    for (uint32_t i = 0; i < r.move_count; ++i) {
        moves.push_back({static_cast<uint8_t>(r.moves[i].face), static_cast<uint8_t>(r.moves[i].quarter_turns)});
    }
    return rubik::format_moves(moves);
}

}  // namespace

TEST_CASE("notation: every row of the accept and reject table") {
    std::ifstream in(std::string(RUBIK_SPEC_DIR) + "/fixtures/notation.txt");
    std::string line;
    int accepted = 0, rejected = 0;
    while (std::getline(in, line)) {
        if (line.empty() || line[0] == '#') continue;
        std::vector<std::string> f;
        size_t start = 0;
        for (size_t tab; (tab = line.find('\t', start)) != std::string::npos; start = tab + 1) {
            f.push_back(line.substr(start, tab - start));
        }
        f.push_back(line.substr(start));
        const std::string input = unescape(f[1]);
        rubik_status status;
        const rubik_parse_result r = parse(input, &status);
        CHECK_EQ(status, RUBIK_STATUS_OK);
        if (f[0] == "accept") {
            ++accepted;
            CHECK_EQ(std::string(reason_name(r.error)) + " " + f[1], "ok " + f[1]);
            CHECK_EQ(moves_text(r), f[2]);
        } else {
            ++rejected;
            CHECK_EQ(std::string(reason_name(r.error)) + " " + f[1].substr(0, 40), f[2] + " " + f[1].substr(0, 40));
            CHECK_EQ(std::to_string(r.error_token_index), f[3]);
            CHECK_EQ(input.substr(r.error_offset, r.error_length), f[4]);
            CHECK_EQ(r.move_count, 0u);
        }
    }
    CHECK(accepted >= 10);
    CHECK(rejected >= 20);
}

TEST_CASE("notation: typographic primes keep their byte offsets for the rejected token") {
    const std::string text = "R\xE2\x80\xB2 U\xE2\x80\x99 Rw\xE2\x80\xB2";  // R′ U’ Rw′
    const rubik_parse_result r = parse(text);
    CHECK_EQ(r.error, RUBIK_PARSE_WIDE_MOVE);
    CHECK_EQ(r.error_token_index, 2u);
    CHECK_EQ(text.substr(r.error_offset, r.error_length), std::string("Rw\xE2\x80\xB2"));
}

TEST_CASE("notation: parsed moves have the documented face and turn values") {
    const rubik_parse_result r = parse("U R2 B'");
    CHECK_EQ(r.move_count, 3u);
    CHECK_EQ(r.moves[0].face, RUBIK_FACE_U);
    CHECK_EQ(r.moves[0].quarter_turns, 1);
    CHECK_EQ(r.moves[1].face, RUBIK_FACE_R);
    CHECK_EQ(r.moves[1].quarter_turns, 2);
    CHECK_EQ(r.moves[2].face, RUBIK_FACE_B);
    CHECK_EQ(r.moves[2].quarter_turns, 3);
}

TEST_CASE("notation: arguments and grammar versions") {
    static rubik_parse_result r;
    r.move_count = 99;
    CHECK_EQ(rubik_parse_moves(nullptr, 3, 1, &r), RUBIK_STATUS_INVALID_ARGUMENT);
    CHECK_EQ(r.move_count, 99u);
    CHECK_EQ(rubik_parse_moves("R", 1, 1, nullptr), RUBIK_STATUS_INVALID_ARGUMENT);
    CHECK_EQ(rubik_parse_moves("R", 1, 0, &r), RUBIK_STATUS_UNSUPPORTED_VERSION);
    CHECK_EQ(rubik_parse_moves("R", 1, 2, &r), RUBIK_STATUS_UNSUPPORTED_VERSION);
    CHECK_EQ(rubik_parse_moves(nullptr, 0, 1, &r), RUBIK_STATUS_OK);
    CHECK_EQ(r.move_count, 0u);
    CHECK_EQ(r.error, RUBIK_PARSE_OK);
}

TEST_CASE("notation: a truncated multi-byte prime is not a prime") {
    const std::string text = "R\xE2\x80";  // first two bytes of U+2032 only
    const rubik_parse_result r = parse(text);
    CHECK_EQ(r.error, RUBIK_PARSE_INVALID_TURN);
    CHECK_EQ(r.error_length, 3u);
}
