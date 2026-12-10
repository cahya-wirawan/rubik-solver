// C interface of the notation parser (rubik_parse_moves).
#include <cstring>

#include "notation.h"
#include "rubik/rubik.h"

namespace {

rubik_parse_error to_c(rubik::ParseError error) {
    switch (error) {
        case rubik::ParseError::none: return RUBIK_PARSE_OK;
        case rubik::ParseError::unknown_token: return RUBIK_PARSE_UNKNOWN_TOKEN;
        case rubik::ParseError::invalid_turn: return RUBIK_PARSE_INVALID_TURN;
        case rubik::ParseError::wide_move: return RUBIK_PARSE_WIDE_MOVE;
        case rubik::ParseError::slice_move: return RUBIK_PARSE_SLICE_MOVE;
        case rubik::ParseError::rotation: return RUBIK_PARSE_ROTATION;
        case rubik::ParseError::too_many_tokens: return RUBIK_PARSE_TOO_MANY_TOKENS;
    }
    return RUBIK_PARSE_UNKNOWN_TOKEN;
}

}  // namespace

extern "C" rubik_status rubik_parse_moves(const char *text, size_t length, int32_t grammar_version,
                                          rubik_parse_result *out) {
    if (!out || (!text && length > 0)) return RUBIK_STATUS_INVALID_ARGUMENT;
    if (grammar_version != rubik::kNotationGrammarVersion) return RUBIK_STATUS_UNSUPPORTED_VERSION;
    try {
        std::memset(out, 0, sizeof(*out));
        const rubik::ParseResult r = rubik::parse_moves(length ? std::string_view(text, length) : std::string_view());
        out->error = to_c(r.error);
        if (r.error != rubik::ParseError::none) {
            out->error_token_index = static_cast<uint32_t>(r.token_index);
            out->error_offset = static_cast<uint32_t>(r.offset);
            out->error_length = static_cast<uint32_t>(r.length);
            return RUBIK_STATUS_OK;
        }
        out->move_count = static_cast<uint32_t>(r.moves.size());
        for (size_t i = 0; i < r.moves.size(); ++i) {
            out->moves[i].face = r.moves[i].face;
            out->moves[i].quarter_turns = r.moves[i].quarter_turns;
        }
        return RUBIK_STATUS_OK;
    } catch (...) {
        return RUBIK_STATUS_INTERNAL_ERROR;
    }
}
