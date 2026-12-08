// Command-line front end to the core library. Each core operation gets a subcommand
// here before it is wired into the app (Implementation Plan §4.1: core first, on the desktop).
#include <cstdio>
#include <cstring>
#include <string>

#include "rubik/rubik.h"

static int usage() {
    std::fprintf(stderr,
                 "usage: rubik <command>\n"
                 "\n"
                 "commands:\n"
                 "  version              print the core API version\n"
                 "  validate FACELETS    check 54 facelets in URFDLB order; exit 0 if no failure\n");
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
    if (status == RUBIK_STATUS_NOT_IMPLEMENTED) {
        std::printf("step 1 passed; piece, orientation and parity checks are not implemented yet\n");
        return 3;
    }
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
    return v.failure_count ? 1 : 0;
}

int main(int argc, char **argv) {
    if (argc < 2) return usage();
    if (std::strcmp(argv[1], "version") == 0) {
        std::printf("%s\n", rubik_api_version_string());
        return 0;
    }
    if (std::strcmp(argv[1], "validate") == 0 && argc == 3) return validate(argv[2]);
    return usage();
}
