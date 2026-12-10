// Move notation, grammar version 1 (TDD §6): whitespace-separated tokens [URFDLB](2|')?, the
// typographic prime (U+2032) and right single quote (U+2019) read as ', at most 200 tokens.
// Wide, slice, and rotation tokens are rejected with a reason that names the token.
#pragma once

#include <cstddef>
#include <cstdint>
#include <string_view>
#include <vector>

#include "moves.h"

namespace rubik {

constexpr int kNotationGrammarVersion = 1;
constexpr size_t kMaxTokens = 200;

enum class ParseError : uint8_t {
    none,
    unknown_token,    // not a move at all, e.g. "X", "(U)", "'"
    invalid_turn,     // a face letter with a bad suffix, e.g. "R3", "R2'", "RU"
    wide_move,        // "r", "Rw", "Uw2"
    slice_move,       // "M", "E2", "S'"
    rotation,         // "x", "y'", "z2"
    too_many_tokens,  // the 201st token
};

struct ParseResult {
    std::vector<Move> moves;  // empty on error
    ParseError error = ParseError::none;
    size_t token_index = 0;   // 0-based index of the rejected token
    size_t offset = 0;        // byte offset of the rejected token in the input
    size_t length = 0;        // its length in bytes
};

// Parses UTF-8 `text` with grammar version 1. The first rejected token stops parsing.
ParseResult parse_moves(std::string_view text);

// "R U2 F'" for a move list.
std::string format_moves(const std::vector<Move> &moves);

}  // namespace rubik
