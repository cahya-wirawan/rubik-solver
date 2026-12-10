#include "notation.h"

#include <string>

namespace rubik {

namespace {

bool is_space(char c) { return c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\v' || c == '\f'; }

// Replaces U+2032 PRIME and U+2019 RIGHT SINGLE QUOTATION MARK with '.
std::string normalize_primes(std::string_view token) {
    std::string out;
    for (size_t i = 0; i < token.size(); ++i) {
        const auto byte = [&token](size_t k) { return static_cast<unsigned char>(token[k]); };
        if (token.size() - i >= 3 && byte(i) == 0xE2 && byte(i + 1) == 0x80 &&
            (byte(i + 2) == 0xB2 || byte(i + 2) == 0x99)) {
            out += '\'';
            i += 2;
        } else {
            out += token[i];
        }
    }
    return out;
}

ParseError classify(const std::string &token, Move *move) {
    if (const auto m = move_from_token(token)) {
        *move = *m;
        return ParseError::none;
    }
    const char first = token[0];
    if (kFaceLetters.find(first) != std::string_view::npos) {
        return token.size() > 1 && token[1] == 'w' ? ParseError::wide_move : ParseError::invalid_turn;
    }
    if (std::string_view("urfdlb").find(first) != std::string_view::npos) return ParseError::wide_move;
    if (std::string_view("MES").find(first) != std::string_view::npos) return ParseError::slice_move;
    if (std::string_view("xyz").find(first) != std::string_view::npos) return ParseError::rotation;
    return ParseError::unknown_token;
}

}  // namespace

ParseResult parse_moves(std::string_view text) {
    ParseResult result;
    size_t index = 0;
    size_t i = 0;
    while (i < text.size()) {
        if (is_space(text[i])) {
            ++i;
            continue;
        }
        const size_t start = i;
        while (i < text.size() && !is_space(text[i])) ++i;
        const std::string_view raw = text.substr(start, i - start);

        ParseError error = ParseError::none;
        Move move{};
        if (index >= kMaxTokens) error = ParseError::too_many_tokens;
        else error = classify(normalize_primes(raw), &move);

        if (error != ParseError::none) {
            result.moves.clear();
            result.error = error;
            result.token_index = index;
            result.offset = start;
            result.length = raw.size();
            return result;
        }
        result.moves.push_back(move);
        ++index;
    }
    return result;
}

std::string format_moves(const std::vector<Move> &moves) {
    std::string out;
    for (const Move &m : moves) {
        if (!out.empty()) out += ' ';
        out += move_name(m);
    }
    return out;
}

}  // namespace rubik
