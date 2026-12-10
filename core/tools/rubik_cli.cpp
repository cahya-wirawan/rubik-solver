// Command-line front end to the core library. Each core operation gets a subcommand
// here before it is wired into the app (Implementation Plan §4.1: core first, on the desktop).
#include <cstdio>
#include <cstring>
#include <iostream>
#include <sstream>
#include <string>

#include "cube_model.h"
#include "moves.h"
#include "notation.h"
#include "rubik/rubik.h"

static int usage() {
    std::fprintf(stderr,
                 "usage: rubik <command>\n"
                 "\n"
                 "commands:\n"
                 "  version              print the core API version\n"
                 "  validate FACELETS    check 54 facelets in URFDLB order (TDD §6); exit 0 if valid\n"
                 "  cubies FACELETS      print cp co ep eo of 54 facelets (? = fits no piece)\n"
                 "  parse TEXT           parse move notation (grammar 1) and print the moves\n"
                 "  apply MOVES [FROM]   apply moves (tokens U R2 F' ...) to FROM (default solved)\n"
                 "  apply-batch          read <facelets>TAB<moves> lines on stdin, print the results\n");
    return 2;
}

static const char *kind_name(rubik_failure_kind kind) {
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
        default: return "unknown";
    }
}

static int validate(const std::string &facelets) {
    rubik_validation v;
    const rubik_status status = rubik_validate(facelets.data(), facelets.size(), &v);
    if (status != RUBIK_STATUS_OK) {
        std::fprintf(stderr, "error: status %d\n", static_cast<int>(status));
        return 2;
    }
    for (uint32_t i = 0; i < v.failure_count; ++i) {
        const rubik_failure &f = v.failures[i];
        std::printf("%s", kind_name(f.kind));
        if (f.symbol) std::printf(" symbol=%c", f.symbol);
        if (f.count) std::printf(" count=%d", f.count);
        if (f.position_count) {
            std::printf(" positions=");
            for (int p = 0; p < f.position_count; ++p) std::printf(p ? ",%d" : "%d", f.positions[p]);
        }
        std::printf("\n");
    }
    if (v.truncated) std::printf("(more failures not shown)\n");
    if (v.failure_count == 0) std::printf("valid\n");
    return v.failure_count ? 1 : 0;
}

static int cubies(const std::string &text) {
    const auto facelets = rubik::facelets_from_string(text);
    if (!facelets) {
        std::fprintf(stderr, "error: expected 54 facelets\n");
        return 2;
    }
    const rubik::PieceReading r = rubik::read_pieces(*facelets);
    auto print = [](const char *name, const auto &pieces, const auto &orientations, bool orientation) {
        std::printf("%s", name);
        for (size_t i = 0; i < pieces.size(); ++i) {
            if (pieces[i] == rubik::kNoPiece) std::printf(" ?");
            else std::printf(" %d", orientation ? orientations[i] : pieces[i]);
        }
        std::printf("\n");
    };
    print("cp", r.corner, r.co, false);
    print("co", r.corner, r.co, true);
    print("ep", r.edge, r.eo, false);
    print("eo", r.edge, r.eo, true);
    return rubik::to_cubies(*facelets) ? 0 : 1;
}

static const char *parse_error_name(rubik::ParseError e) {
    switch (e) {
        case rubik::ParseError::none: return "ok";
        case rubik::ParseError::unknown_token: return "unknown token";
        case rubik::ParseError::invalid_turn: return "invalid turn";
        case rubik::ParseError::wide_move: return "wide moves are not supported";
        case rubik::ParseError::slice_move: return "slice moves are not supported";
        case rubik::ParseError::rotation: return "cube rotations are not supported";
        case rubik::ParseError::too_many_tokens: return "more than 200 tokens";
    }
    return "?";
}

static int parse_cmd(const std::string &text) {
    const rubik::ParseResult r = rubik::parse_moves(text);
    if (r.error != rubik::ParseError::none) {
        std::fprintf(stderr, "token %zu '%s' rejected (%s)\n", r.token_index, text.substr(r.offset, r.length).c_str(),
                     parse_error_name(r.error));
        return 1;
    }
    std::printf("%s\n", rubik::format_moves(r.moves).c_str());
    return 0;
}

// Facelets after applying `moves` to `from`, or an error message starting with "error:".
static std::string apply_text(const std::string &from, const std::string &moves) {
    const auto facelets = rubik::facelets_from_string(from);
    if (!facelets) return "error: expected 54 facelets";
    auto state = rubik::to_cubies(*facelets);
    if (!state) return "error: a piece is unknown or duplicated";
    const rubik::ParseResult parsed = rubik::parse_moves(moves);
    if (parsed.error != rubik::ParseError::none) {
        return "error: token " + std::to_string(parsed.token_index) + " '" +
               moves.substr(parsed.offset, parsed.length) + "' rejected (" + parse_error_name(parsed.error) + ")";
    }
    for (const rubik::Move &move : parsed.moves) state = rubik::apply_move(*state, move);
    return rubik::to_string(rubik::to_facelets(*state));
}

static int apply_cmd(const std::string &moves, const std::string &from) {
    const std::string out = apply_text(from, moves);
    const bool failed = out.rfind("error:", 0) == 0;
    std::fprintf(failed ? stderr : stdout, "%s\n", out.c_str());
    return failed ? 2 : 0;
}

static int apply_batch() {
    std::string line;
    int failures = 0;
    while (std::getline(std::cin, line)) {
        const size_t tab = line.find('\t');
        const std::string out = tab == std::string::npos
                                    ? std::string("error: expected <facelets>TAB<moves>")
                                    : apply_text(line.substr(0, tab), line.substr(tab + 1));
        failures += out.rfind("error:", 0) == 0;
        std::printf("%s\n", out.c_str());
    }
    return failures ? 1 : 0;
}

int main(int argc, char **argv) {
    if (argc < 2) return usage();
    if (std::strcmp(argv[1], "version") == 0) {
        std::printf("%s\n", rubik_api_version_string());
        return 0;
    }
    if (std::strcmp(argv[1], "validate") == 0 && argc == 3) return validate(argv[2]);
    if (std::strcmp(argv[1], "cubies") == 0 && argc == 3) return cubies(argv[2]);
    if (std::strcmp(argv[1], "apply") == 0 && (argc == 3 || argc == 4)) {
        return apply_cmd(argv[2], argc == 4 ? argv[3] : rubik::to_string(rubik::to_facelets(rubik::CubieCube::solved())));
    }
    if (std::strcmp(argv[1], "apply-batch") == 0 && argc == 2) return apply_batch();
    if (std::strcmp(argv[1], "parse") == 0 && argc == 3) return parse_cmd(argv[2]);
    return usage();
}
