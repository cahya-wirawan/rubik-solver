// Command-line front end to the core library. Each core operation gets a subcommand
// here before it is wired into the app (Implementation Plan §4.1: core first, on the desktop).
#include <algorithm>
#include <array>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <iostream>
#include <optional>
#include <sstream>
#include <string>
#include <vector>

#include "color_classification.h"
#include "cube_model.h"
#include "frame_analysis.h"
#include "moves.h"
#include "notation.h"
#include "solver.h"
#include "vision.h"
#include "rubik/rubik.h"

static int usage() {
    std::fprintf(stderr,
                 "usage: rubik <command>\n"
                 "\n"
                 "commands:\n"
                 "  version              print the core API version\n"
                 "  opencv               print the linked OpenCV version and modules (D-017)\n"
                 "  analyze IMAGE.ppm [--rotation N] [--mirror] [--roi X,Y,W,H] [--repeat N] [--json]\n"
                 "  analyze FRAME.nv12|- --nv12 WxH [--range full|video] [--matrix 601|709] [same options]\n"
                 "      (tightly packed 4:2:0 bi-planar frame as the scan recorder stores it, S3-05)\n"
                 "                       find a cube face in a binary PPM (P6) frame (TDD §7.1); print flags,\n"
                 "                       corners, each cell's CIELAB sample, and the time per analysis\n"
                 "  classify [--json]    stdin: lines FACE L a b ... (27 numbers, one cell sample per grid cell)\n"
                 "                       for faces URFDLB, one line per frame; combine each face's frames and\n"
                 "                       classify every sticker against the six centres (TDD §7.1 step 4)\n"
                 "  stability            stdin: corners + Lab per frame; frame-to-frame change and\n"
                 "                       whether auto-capture counts it as steady (D-019)\n"
                 "  check-centre FACE L a b [KNOWN L a b]...\n"
                 "                       whether a centre sample has FACE's default colour (D-021), given\n"
                 "                       the centres captured so far; prints ok, unsure or wrong LOOKS_LIKE\n"
                 "  build-state          stdin as classify: the scanned cube (TDD §5.1 buildState), its\n"
                 "                       unresolved stickers, validation, and confidence-ranked fixes\n"
                 "  validate FACELETS    check 54 facelets in URFDLB order (TDD §6); exit 0 if valid\n"
                 "  cubies FACELETS      print cp co ep eo of 54 facelets (? = fits no piece)\n"
                 "  parse TEXT           parse move notation (grammar 1) and print the moves\n"
                 "  apply MOVES [FROM]   apply moves (tokens U R2 F' ...) to FROM (default solved)\n"
                 "  apply-batch          read <facelets>TAB<moves> lines on stdin, print the results\n"
                 "  solve FACELETS [--target FACELETS] [--budget-ms N] [--max-length N] [--fallback-length N]\n"
                 "                       solve (two-phase, TDD §7.3); print the moves, else the outcome\n"
                 "  solve-batch [--budget-ms N] [--max-length N] [--fallback-length N]   stdin: LABEL<TAB>FACELETS[<TAB>TARGET]\n"
                 "                       read <label>TAB<facelets> lines on stdin, print\n"
                 "                       <label>TAB<outcome>TAB<microseconds>TAB<moves> per line\n"
                 "  tables               build the solver tables and verify format, bounds, checksum\n"
                 "  fixes FACELETS       suggest guided fixes for an invalid cube (TDD §7.2)\n"
                 "  explain FACELETS     physical corrections for a cube that cannot be solved by turning\n"
                 "  fix-bench            stdin: the invalid-state corpus; time validate + suggest fixes\n");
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

struct SolveOptions {
    std::string target;
    long budget_ms = 2000;
    int max_length = 21;
    int fallback_length = 0;
};

// Parses [--target F] [--budget-ms N] [--max-length N] [--fallback-length N] from argv[first..]; false on bad input.
static bool parse_solve_options(int argc, char **argv, int first, bool allow_target, SolveOptions &options) {
    for (int i = first; i < argc; i += 2) {
        if (i + 1 >= argc) return false;
        const std::string flag = argv[i];
        const char *value = argv[i + 1];
        char *end = nullptr;
        if (flag == "--target" && allow_target) {
            options.target = value;
        } else if (flag == "--budget-ms") {
            options.budget_ms = std::strtol(value, &end, 10);
            if (*value == '\0' || *end != '\0' || options.budget_ms < 0) return false;
        } else if (flag == "--fallback-length") {
            const long n = std::strtol(value, &end, 10);
            if (*value == '\0' || *end != '\0' || n < 0 || n > 25) return false;
            options.fallback_length = static_cast<int>(n);
        } else if (flag == "--max-length") {
            const long n = std::strtol(value, &end, 10);
            if (*value == '\0' || *end != '\0' || n < 0 || n > 25) return false;
            options.max_length = static_cast<int>(n);
        } else {
            return false;
        }
    }
    return true;
}

// The cubie state of 54 facelets, or nothing if they are not a valid, solvable cube.
static std::optional<rubik::CubieCube> solvable_state(const std::string &text) {
    const auto facelets = rubik::facelets_from_string(text);
    if (!facelets) return std::nullopt;
    for (size_t face = 0; face < rubik::kFaceLetters.size(); ++face) {
        if ((*facelets)[9 * face + 4] != rubik::kFaceLetters[face]) return std::nullopt;
    }
    const auto state = rubik::to_cubies(*facelets);
    if (!state || !rubik::is_valid_solvable(*state)) return std::nullopt;
    return state;
}

// Solves `facelets` (towards `target` unless empty); fills `moves` on success.
static rubik::SolveOutcome solve_text(const std::string &facelets, const std::string &target, const SolveOptions &options,
                                      std::string &moves) {
    const auto start = solvable_state(facelets);
    if (!start) return rubik::SolveOutcome::invalid_state;
    rubik::SolveRequest request{*start,          std::nullopt, std::chrono::milliseconds(options.budget_ms),
                                options.max_length, nullptr,                  options.fallback_length};
    if (!target.empty()) {
        const auto goal = solvable_state(target);
        if (!goal) return rubik::SolveOutcome::invalid_state;
        request.target = *goal;
    }
    const rubik::SolveResult result = rubik::solve(request);
    moves = rubik::format_moves(result.moves);
    return result.outcome;
}

static int solve_cmd(const std::string &facelets, const SolveOptions &options) {
    std::string moves;
    const rubik::SolveOutcome outcome = solve_text(facelets, options.target, options, moves);
    if (outcome != rubik::SolveOutcome::ok) {
        std::printf("%s\n", rubik::outcome_name(outcome));
        return 1;
    }
    std::printf("%s\n", moves.c_str());
    return 0;
}

static int tables_cmd() {
    const auto start = std::chrono::steady_clock::now();
    const rubik::SolverTableInfo info = rubik::solver_table_info();
    const auto ms = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - start).count();
    std::printf("format %d\ngenerator %s\nbuilt %s in %.1f ms\nbounds %s\nchecksum 0x%016llx\nexpected 0x%016llx\n",
                info.format_version, info.generator, info.built ? "yes" : "no", ms, info.bounds_ok ? "ok" : "FAILED",
                static_cast<unsigned long long>(info.checksum),
                static_cast<unsigned long long>(info.expected_checksum));
    const bool ok = info.built && info.bounds_ok && info.checksum == info.expected_checksum;
    std::printf("%s\n", ok ? "verified" : "NOT verified");
    return ok ? 0 : 1;
}

static int solve_batch(const SolveOptions &options) {
    // Build the tables before timing the first state, and report how long that took.
    const auto build_start = std::chrono::steady_clock::now();
    const bool ready = rubik::prepare_solver_tables();
    const auto build_us =
        std::chrono::duration_cast<std::chrono::microseconds>(std::chrono::steady_clock::now() - build_start).count();
    std::fprintf(stderr, "tables: %s in %lld us\n", ready ? "built" : "unavailable", static_cast<long long>(build_us));
    std::string line;
    int failures = 0;
    while (std::getline(std::cin, line)) {
        // <label><TAB><facelets>[<TAB><target facelets>]; no target means solved.
        const size_t tab = line.find('\t');
        const std::string label = tab == std::string::npos ? line : line.substr(0, tab);
        std::string facelets = tab == std::string::npos ? std::string() : line.substr(tab + 1);
        std::string target;
        const size_t tab2 = facelets.find('\t');
        if (tab2 != std::string::npos) {
            target = facelets.substr(tab2 + 1);
            facelets.resize(tab2);
        }
        std::string moves;
        const auto start = std::chrono::steady_clock::now();
        const rubik::SolveOutcome outcome = solve_text(facelets, target, options, moves);
        const auto micros =
            std::chrono::duration_cast<std::chrono::microseconds>(std::chrono::steady_clock::now() - start).count();
        failures += outcome != rubik::SolveOutcome::ok;
        std::printf("%s\t%s\t%lld\t%s\n", label.c_str(), rubik::outcome_name(outcome), static_cast<long long>(micros),
                    moves.c_str());
    }
    return failures ? 1 : 0;
}

static void print_fix(const rubik_fix &fix) {
    switch (fix.kind) {
        case RUBIK_FIX_RECOLOR: std::printf("recolor %d %c", fix.positions[0], fix.symbol); break;
        case RUBIK_FIX_SWAP: std::printf("swap %d %d", fix.positions[0], fix.positions[1]); break;
        case RUBIK_FIX_ROTATE_FACE: std::printf("rotate %c %d", fix.symbol, fix.quarter_turns); break;
        default: std::printf("kind %d", static_cast<int>(fix.kind)); break;
    }
    std::printf("\t%.*s\n", RUBIK_FACELET_COUNT, fix.facelets);
}

static int fixes_cmd(const std::string &facelets) {
    rubik_fix_result r;
    if (rubik_suggest_fixes(facelets.data(), facelets.size(), nullptr, &r) != RUBIK_STATUS_OK) return 2;
    for (uint32_t i = 0; i < r.fix_count; ++i) print_fix(r.fixes[i]);
    std::printf("candidates=%u tied=%u\n", r.candidate_count, r.tied_count);
    return r.fix_count ? 0 : 1;
}

static int explain_cmd(const std::string &facelets) {
    static const char *const kCorners[] = {"URF", "UFL", "ULB", "UBR", "DFR", "DLF", "DBL", "DRB"};
    static const char *const kEdges[] = {"UR", "UF", "UL", "UB", "DR", "DF", "DL", "DB", "FR", "FL", "BL", "BR"};
    rubik_unsolvable_help h;
    if (rubik_explain_unsolvable(facelets.data(), facelets.size(), &h) != RUBIK_STATUS_OK) return 2;
    for (uint32_t i = 0; i < h.correction_count; ++i) {
        const rubik_correction &c = h.corrections[i];
        switch (c.kind) {
            case RUBIK_CORRECTION_TWIST_CORNER:
                std::printf("twist %s %s\n", kCorners[c.pieces[0]], c.quarter_turns == 1 ? "clockwise" : "counterclockwise");
                break;
            case RUBIK_CORRECTION_FLIP_EDGE: std::printf("flip %s\n", kEdges[c.pieces[0]]); break;
            case RUBIK_CORRECTION_SWAP_EDGES: std::printf("swap %s %s\n", kEdges[c.pieces[0]], kEdges[c.pieces[1]]); break;
            default: std::printf("kind %d\n", static_cast<int>(c.kind)); break;
        }
    }
    if (h.correction_count) std::printf("%.*s\n", RUBIK_FACELET_COUNT, h.facelets);
    return h.correction_count ? 0 : 1;
}

// Times validate + suggest fixes per row of spec/fixtures/fix-corpus.txt (TDD §10.1: p95 <= 50 ms).
static int fix_bench() {
    std::vector<long long> micros;
    std::string line;
    int missing = 0;
    while (std::getline(std::cin, line)) {
        if (line.empty() || line[0] == '#') continue;
        std::istringstream fields(line);
        std::string kind, label, invalid, original;
        std::getline(fields, kind, '\t');
        std::getline(fields, label, '\t');
        std::getline(fields, invalid, '\t');
        std::getline(fields, original, '\t');
        const auto start = std::chrono::steady_clock::now();
        rubik_validation v;
        rubik_fix_result r;
        rubik_validate(invalid.data(), invalid.size(), &v);
        rubik_suggest_fixes(invalid.data(), invalid.size(), nullptr, &r);
        micros.push_back(std::chrono::duration_cast<std::chrono::microseconds>(std::chrono::steady_clock::now() - start).count());
        bool found = false;
        for (uint32_t i = 0; i < r.fix_count; ++i) found |= std::string(r.fixes[i].facelets, RUBIK_FACELET_COUNT) == original;
        missing += !found && r.tied_count <= RUBIK_MAX_FIXES;
    }
    if (micros.empty()) return 2;
    std::sort(micros.begin(), micros.end());
    const auto pct = [&](double p) { return micros[static_cast<size_t>(p * static_cast<double>(micros.size() - 1))]; };
    std::printf("cases=%zu p50=%lldus p95=%lldus max=%lldus seeded-fix-missing=%d\n", micros.size(), pct(0.5), pct(0.95),
                micros.back(), missing);
    return missing ? 1 : 0;
}

// Reads a binary PPM (P6, maxval 255) into RGBA bytes. OpenCV is built without image codecs.
static bool read_ppm(const char *path, std::vector<uint8_t> &rgba, int &width, int &height) {
    std::FILE *file = std::fopen(path, "rb");
    if (!file) return false;
    char magic[3] = {0, 0, 0};
    int maxval = 0;
    const bool header = std::fscanf(file, "%2s %d %d %d", magic, &width, &height, &maxval) == 4 &&
                        std::string(magic) == "P6" && maxval == 255 && width > 0 && height > 0 &&
                        width <= 8192 && height <= 8192 && std::fgetc(file) != EOF;
    if (!header) {
        std::fclose(file);
        return false;
    }
    const size_t pixels = static_cast<size_t>(width) * static_cast<size_t>(height);
    std::vector<uint8_t> rgb(pixels * 3);
    const bool ok = std::fread(rgb.data(), 1, rgb.size(), file) == rgb.size();
    std::fclose(file);
    rgba.assign(pixels * 4, 255);
    for (size_t k = 0; k < pixels; ++k) std::memcpy(&rgba[k * 4], &rgb[k * 3], 3);
    return ok;
}

// Reads a whole file, or standard input for "-".
static bool read_all(const char *path, std::vector<uint8_t> &bytes) {
    const bool stdin_input = std::strcmp(path, "-") == 0;
    std::FILE *file = stdin_input ? stdin : std::fopen(path, "rb");
    if (!file) return false;
    uint8_t chunk[1 << 16];
    size_t got = 0;
    while ((got = std::fread(chunk, 1, sizeof chunk, file)) > 0) bytes.insert(bytes.end(), chunk, chunk + got);
    const bool ok = !std::ferror(file);
    if (!stdin_input) std::fclose(file);
    return ok;
}

static int analyze_cmd(int argc, char **argv) {
    rubik_frame frame{};
    int repeat = 1, nv12_width = 0, nv12_height = 0;
    bool json = false;
    frame.range = RUBIK_YUV_RANGE_FULL;
    frame.matrix = RUBIK_YUV_MATRIX_BT709;
    for (int k = 3; k < argc; ++k) {
        const std::string arg = argv[k];
        if (arg == "--mirror") {
            frame.mirrored = 1;
        } else if (arg == "--json") {
            json = true;
        } else if (arg == "--rotation" && k + 1 < argc) {
            frame.rotation = std::atoi(argv[++k]);
        } else if (arg == "--repeat" && k + 1 < argc) {
            repeat = std::max(1, std::atoi(argv[++k]));
        } else if (arg == "--nv12" && k + 1 < argc && std::sscanf(argv[++k], "%dx%d", &nv12_width, &nv12_height) == 2) {
        } else if (arg == "--range" && k + 1 < argc) {
            const std::string v = argv[++k];
            if (v != "full" && v != "video") return usage();
            frame.range = v == "full" ? RUBIK_YUV_RANGE_FULL : RUBIK_YUV_RANGE_VIDEO;
        } else if (arg == "--matrix" && k + 1 < argc) {
            const std::string v = argv[++k];
            if (v != "601" && v != "709") return usage();
            frame.matrix = v == "601" ? RUBIK_YUV_MATRIX_BT601 : RUBIK_YUV_MATRIX_BT709;
        } else if (arg == "--roi" && k + 1 < argc &&
                   std::sscanf(argv[++k], "%f,%f,%f,%f", &frame.roi_x, &frame.roi_y, &frame.roi_width,
                               &frame.roi_height) == 4) {
        } else {
            return usage();
        }
    }
    std::vector<uint8_t> pixels;
    if (nv12_width > 0) {
        // Y plane, then interleaved CbCr at half resolution (rounded up), no padding.
        const size_t w = static_cast<size_t>(nv12_width), h = static_cast<size_t>(nv12_height);
        const size_t cw = (w + 1) / 2, ch = (h + 1) / 2;
        if (nv12_width > 8192 || nv12_height < 1 || nv12_height > 8192 || !read_all(argv[2], pixels) ||
            pixels.size() != w * h + cw * ch * 2) {
            std::fprintf(stderr, "cannot read %s as a %dx%d NV12 frame\n", argv[2], nv12_width, nv12_height);
            return 2;
        }
        frame.format = RUBIK_PIXEL_FORMAT_YUV420;
        frame.width = nv12_width;
        frame.height = nv12_height;
        frame.planes[0] = {pixels.data(), w * h, nv12_width, 1};
        frame.planes[1] = {pixels.data() + w * h, cw * ch * 2, static_cast<int32_t>(cw * 2), 2};
        frame.planes[2] = {pixels.data() + w * h + 1, cw * ch * 2 - 1, static_cast<int32_t>(cw * 2), 2};
    } else {
        if (!read_ppm(argv[2], pixels, frame.width, frame.height)) {
            std::fprintf(stderr, "cannot read %s as a binary PPM (P6, maxval 255)\n", argv[2]);
            return 2;
        }
        frame.format = RUBIK_PIXEL_FORMAT_RGBA8;
        frame.planes[0] = {pixels.data(), pixels.size(), frame.width * 4, 4};
    }
    if (!rubik::vision::frame_is_valid(frame)) {
        std::fprintf(stderr, "invalid frame arguments\n");
        return 2;
    }
    rubik_frame_analysis result;
    rubik::vision::FrameMeasures m;
    const auto start = std::chrono::steady_clock::now();
    for (int k = 0; k < repeat; ++k) rubik::vision::analyze_frame(frame, result, rubik::vision::frame_thresholds(), &m);
    const double ms = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - start).count() / repeat;
    const char *names[] = {"no_grid", "low_light", "glare", "blur", "clipped", "too_small", "skewed"};
    std::string flags;
    for (int k = 0; k < 7; ++k) {
        if (result.quality & (1 << k)) {
            flags += std::string(flags.empty() ? "" : ",") + (json ? "\"" : "") + names[k] + (json ? "\"" : "");
        }
    }
    if (json) {
        // One line, for scripts/calibrate_scan.py.
        std::printf("{\"quality\":%d,\"flags\":[%s],\"grid_found\":%s,\"brightness\":%.5f,\"sharpness\":%.5f,"
                    "\"glare\":%.5f,\"measures\":{\"brightness\":%.5f,\"sharpness\":%.5f,\"max_cell_glare\":%.5f,"
                    "\"corner_margin\":%.5f,\"size\":%.5f,\"aspect\":%.5f,\"max_angle_error\":%.3f},\"corners\":[",
                    result.quality, flags.c_str(), result.grid_found ? "true" : "false", result.brightness,
                    result.sharpness, result.glare, m.brightness, m.sharpness, m.max_cell_glare, m.corner_margin,
                    m.size, m.aspect, m.max_angle_error);
        for (int k = 0; k < 4 && result.grid_found; ++k) {
            std::printf("%s[%.5f,%.5f]", k ? "," : "", result.corners[k][0], result.corners[k][1]);
        }
        std::printf("],\"cells\":[");
        for (int k = 0; k < RUBIK_GRID_CELLS && result.grid_found; ++k) {
            const rubik_cell_sample &c = result.cells[k];
            std::printf("%s{\"lab\":[%.2f,%.2f,%.2f],\"rgb\":[%.4f,%.4f,%.4f],\"spread\":%.2f,\"coverage\":%.3f,"
                        "\"glare\":%.3f}",
                        k ? "," : "", c.lab[0], c.lab[1], c.lab[2], c.rgb[0], c.rgb[1], c.rgb[2], c.spread,
                        c.coverage, c.glare);
        }
        std::printf("],\"milliseconds\":%.3f}\n", ms);
        return 0;
    }
    std::printf("quality %s\nbrightness %.3f sharpness %.3f glare %.3f\n", flags.empty() ? "ok" : flags.c_str(),
                result.brightness, result.sharpness, result.glare);
    std::printf("measures max_cell_glare %.3f corner_margin %.3f size %.3f aspect %.3f max_angle_error %.1f\n",
                m.max_cell_glare, m.corner_margin, m.size, m.aspect, m.max_angle_error);
    if (result.grid_found) {
        std::printf("corners");
        for (const auto &c : result.corners) std::printf(" %.4f,%.4f", c[0], c[1]);
        std::printf("\n");
        for (int k = 0; k < RUBIK_GRID_CELLS; ++k) {
            const rubik_cell_sample &c = result.cells[k];
            std::printf("cell %d lab %.1f %.1f %.1f rgb %.3f %.3f %.3f spread %.1f coverage %.2f glare %.2f\n", k,
                        c.lab[0], c.lab[1], c.lab[2], c.rgb[0], c.rgb[1], c.rgb[2], c.spread, c.coverage, c.glare);
        }
    }
    std::printf("time %.2f ms per analysis\n", ms);
    return 0;
}

// Reads frames of the six faces as CIELAB cell samples, combines and classifies them. Faces are
// given by letter; letters in the output are the colour of each face's centre (U R F D L B),
// '?' where unresolved.
// Reads "FACE L a b ... (27 numbers)" lines from stdin, one per frame, into frames per face
// (URFDLB). False after printing the problem.
static bool read_face_frames(std::array<std::vector<rubik_frame_analysis>, 6> &frames) {
    const std::string order = "URFDLB";
    std::string line;
    int line_number = 0;
    while (std::getline(std::cin, line)) {
        ++line_number;
        std::istringstream in(line);
        std::string face;
        if (!(in >> face) || face[0] == '#') continue;
        const size_t index = order.find(face);
        rubik_frame_analysis f{};
        f.grid_found = 1;
        bool ok = face.size() == 1 && index != std::string::npos;
        for (int k = 0; k < RUBIK_GRID_CELLS && ok; ++k)
            ok = static_cast<bool>(in >> f.cells[k].lab[0] >> f.cells[k].lab[1] >> f.cells[k].lab[2]);
        std::string extra;
        if (!ok || (in >> extra)) {
            std::fprintf(stderr, "line %d: expected a face letter (URFDLB) and 27 numbers\n", line_number);
            return false;
        }
        frames[index].push_back(f);
    }
    return true;
}

static int classify_cmd(bool json) {
    const std::string order = "URFDLB";
    std::array<std::vector<rubik_frame_analysis>, 6> frames;
    if (!read_face_frames(frames)) return 2;
    std::array<rubik::vision::FaceSamples, 6> faces;
    for (size_t k = 0; k < 6; ++k) {
        if (!rubik::vision::combine_frames(frames[k], faces[k])) {
            std::fprintf(stderr, "no samples for face %c\n", order[k]);
            return 2;
        }
    }
    const rubik::vision::CubeReading r = rubik::vision::classify(faces);
    const auto letter = [&](int colour) { return colour < 0 ? '?' : order[static_cast<size_t>(colour)]; };
    if (json) {
        std::printf("{\"faces\":[");
        for (size_t k = 0; k < 6; ++k) {
            std::string letters;
            for (const auto &s : r.stickers[k]) letters += s.resolved ? letter(s.colour) : '?';
            std::printf("%s{\"face\":\"%c\",\"letters\":\"%s\",\"cells\":[", k ? "," : "", order[k], letters.c_str());
            for (size_t c = 0; c < RUBIK_GRID_CELLS; ++c) {
                const auto &s = r.stickers[k][c];
                const auto &lab = faces[k][c];
                std::printf("%s{\"colour\":\"%c\",\"runner_up\":\"%c\",\"distance\":%.3f,\"runner_up_distance\":%.3f,"
                            "\"confidence\":%.4f,\"resolved\":%s,\"lab\":[%.2f,%.2f,%.2f]}",
                            c ? "," : "", letter(s.colour), letter(s.runner_up), s.distance, s.runner_up_distance,
                            s.confidence, s.resolved ? "true" : "false", lab.l, lab.a, lab.b);
            }
            std::printf("]}");
        }
        std::printf("],\"counts\":{");
        for (size_t k = 0; k < 6; ++k) std::printf("%s\"%c\":%d", k ? "," : "", order[k], r.counts[k]);
        std::printf("},\"unresolved\":%d}\n", r.unresolved);
        return 0;
    }
    for (size_t k = 0; k < 6; ++k) {
        std::printf("%c ", order[k]);
        for (const auto &s : r.stickers[k]) std::printf("%c", s.resolved ? letter(s.colour) : '?');
        std::printf("  confidence");
        for (const auto &s : r.stickers[k]) std::printf(" %.2f", s.confidence);
        std::printf("\n");
    }
    std::printf("unresolved %d\n", r.unresolved);
    return 0;
}

// Frame-to-frame stability for auto-capture (D-019): stdin lines "x0 y0 x1 y1 x2 y2 x3 y3"
// (grid corners, top-left clockwise, fractions) then 27 Lab numbers, one frame per line, or
// "-" for a frame without a grid; a blank line starts a new burst. Prints one line per
// consecutive pair: corner shift, colour change, stable (1/0); "-" when either has no grid.
static int stability_cmd() {
    std::string line;
    std::optional<rubik_frame_analysis> previous;
    int line_number = 0;
    while (std::getline(std::cin, line)) {
        ++line_number;
        if (line.find_first_not_of(" \t\r") == std::string::npos) {
            previous.reset();
            continue;
        }
        rubik_frame_analysis f{};
        if (line.find_first_not_of(" \t\r-") != std::string::npos) {
            std::istringstream in(line);
            bool ok = true;
            for (auto &corner : f.corners) ok = ok && static_cast<bool>(in >> corner[0] >> corner[1]);
            for (auto &cell : f.cells) ok = ok && static_cast<bool>(in >> cell.lab[0] >> cell.lab[1] >> cell.lab[2]);
            std::string extra;
            if (!ok || (in >> extra)) {
                std::fprintf(stderr, "line %d: expected 8 corner and 27 Lab numbers, or -\n", line_number);
                return 2;
            }
            f.grid_found = 1;
        }
        if (previous) {
            const auto change = rubik::vision::frame_change(*previous, f);
            if (change) {
                std::printf("%.4f %.3f %d\n", change->corner_shift, change->colour_change,
                            rubik::vision::frames_stable(*previous, f) ? 1 : 0);
            } else {
                std::printf("-\n");
            }
        }
        previous = f;
    }
    return 0;
}

// rubik_check_centre (D-021): argv FACE L a b, then any captured centres as FACE L a b.
static int check_centre_cmd(int argc, char **argv) {
    static const char kFaces[] = "URFDLB";
    auto face_of = [](const char *s) -> int {
        const char *p = std::strchr(kFaces, s[0]);
        return s[0] != '\0' && s[1] == '\0' && p != nullptr ? static_cast<int>(p - kFaces) : -1;
    };
    auto lab_of = [](char **v, float out[3]) {
        for (int k = 0; k < 3; ++k) {
            char *end = nullptr;
            out[k] = std::strtof(v[k], &end);
            if (end == v[k] || *end != '\0') return false;
        }
        return true;
    };
    if ((argc - 2) % 4 != 0 || argc < 6) return usage();
    const int face = face_of(argv[2]);
    float centre[3], anchors[6][3] = {};
    uint32_t known = 0;
    if (face < 0 || !lab_of(argv + 3, centre)) return usage();
    for (int i = 6; i < argc; i += 4) {
        const int k = face_of(argv[i]);
        if (k < 0 || !lab_of(argv + i + 1, anchors[k])) return usage();
        known |= 1u << k;
    }
    rubik_centre_check check{};
    if (rubik_check_centre(centre, face, anchors, known, &check) != RUBIK_STATUS_OK) return usage();
    if (check.verdict == RUBIK_CENTRE_WRONG) {
        std::printf("wrong %c\n", kFaces[check.looks_like]);
        return 1;
    }
    std::printf("%s\n", check.verdict == RUBIK_CENTRE_OK ? "ok" : "unsure");
    return 0;
}

// rubik_build_state on the same input as classify, then validation and, if the state is not
// legal, the guided fixes ranked by the scan's confidence (TDD §7.1 steps 4-5, §7.2).
static int build_state_cmd() {
    std::array<std::vector<rubik_frame_analysis>, 6> frames;
    if (!read_face_frames(frames)) return 2;
    std::array<rubik_face_capture, 6> faces;
    for (size_t k = 0; k < 6; ++k) {
        faces[k] = {frames[k].data(), static_cast<uint32_t>(frames[k].size()), 0};
    }
    rubik_scan_state state;
    if (rubik_build_state(faces.data(), &state) != RUBIK_STATUS_OK) {
        std::fprintf(stderr, "every face needs 1 to %d frames\n", RUBIK_MAX_FACE_FRAMES);
        return 2;
    }
    const std::string facelets(state.facelets, RUBIK_FACELET_COUNT);
    std::printf("facelets %s\n", facelets.c_str());
    std::printf("unresolved %u", state.unresolved_count);
    for (size_t k = 0; k < RUBIK_FACELET_COUNT; ++k) {
        if (state.hints[k] & RUBIK_STICKER_UNRESOLVED) std::printf(" %zu(%c/%c)", k, state.facelets[k], state.runner_up[k]);
    }
    std::printf("\nsimilar centres 0x%02x\n", state.similar_centres);
    rubik_validation v;
    rubik_validate(state.facelets, RUBIK_FACELET_COUNT, &v);
    if (v.failure_count == 0) {
        std::printf("valid\n");
        return 0;
    }
    rubik_fix_result fixes;
    rubik_suggest_fixes(state.facelets, RUBIK_FACELET_COUNT, state.confidence, &fixes);
    std::printf("invalid; %u fix(es), %u tied\n", fixes.fix_count, fixes.tied_count);
    for (uint32_t n = 0; n < fixes.fix_count; ++n) {
        std::printf("fix %u %.*s\n", n + 1, RUBIK_FACELET_COUNT, fixes.fixes[n].facelets);
    }
    return 1;
}

int main(int argc, char **argv) {
    if (argc < 2) return usage();
    if (std::strcmp(argv[1], "tables") == 0 && argc == 2) return tables_cmd();
    if (std::strcmp(argv[1], "analyze") == 0 && argc >= 3) return analyze_cmd(argc, argv);
    if (std::strcmp(argv[1], "opencv") == 0 && argc == 2) {
        std::printf("OpenCV %s (%s)\n", rubik::vision::opencv_version().c_str(), rubik::vision::opencv_modules().c_str());
        return 0;
    }
    if (std::strcmp(argv[1], "version") == 0) {
        std::printf("%s\n", rubik_api_version_string());
        return 0;
    }
    if (std::strcmp(argv[1], "classify") == 0 && argc <= 3) {
        if (argc == 3 && std::strcmp(argv[2], "--json") != 0) return usage();
        return classify_cmd(argc == 3);
    }
    if (std::strcmp(argv[1], "build-state") == 0 && argc == 2) return build_state_cmd();
    if (std::strcmp(argv[1], "stability") == 0 && argc == 2) return stability_cmd();
    if (std::strcmp(argv[1], "check-centre") == 0) return check_centre_cmd(argc, argv);
    if (std::strcmp(argv[1], "validate") == 0 && argc == 3) return validate(argv[2]);
    if (std::strcmp(argv[1], "cubies") == 0 && argc == 3) return cubies(argv[2]);
    if (std::strcmp(argv[1], "apply") == 0 && (argc == 3 || argc == 4)) {
        return apply_cmd(argv[2], argc == 4 ? argv[3] : rubik::to_string(rubik::to_facelets(rubik::CubieCube::solved())));
    }
    if (std::strcmp(argv[1], "apply-batch") == 0 && argc == 2) return apply_batch();
    if (std::strcmp(argv[1], "parse") == 0 && argc == 3) return parse_cmd(argv[2]);
    if (std::strcmp(argv[1], "fixes") == 0 && argc == 3) return fixes_cmd(argv[2]);
    if (std::strcmp(argv[1], "explain") == 0 && argc == 3) return explain_cmd(argv[2]);
    if (std::strcmp(argv[1], "fix-bench") == 0 && argc == 2) return fix_bench();
    if (std::strcmp(argv[1], "solve") == 0 && argc >= 3) {
        SolveOptions options;
        if (!parse_solve_options(argc, argv, 3, true, options)) return usage();
        return solve_cmd(argv[2], options);
    }
    if (std::strcmp(argv[1], "solve-batch") == 0) {
        SolveOptions options;
        if (!parse_solve_options(argc, argv, 2, false, options)) return usage();
        return solve_batch(options);
    }
    return usage();
}
