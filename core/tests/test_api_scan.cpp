// Scan state through the C API (S3-04): rubik_build_state on the development recordings'
// combined samples (spec/fixtures/classification.txt), grid rotation, duplicate centres,
// argument checks, and the S3-04 target: a seeded misread is the top guided fix
// (rubik_suggest_fixes with the scan's confidence) in at least 80% of cases.
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <sstream>
#include <string>
#include <vector>

#include "check.h"
#include "color_classification.h"
#include "rubik/rubik.h"

namespace {

const std::string kOrder = "URFDLB";

struct Session {
    std::string id;
    std::string truth;  // 54 letters, URFDLB (the recorder's capture pose is the TDD §6 orientation)
    std::array<std::array<std::array<float, 3>, 9>, 6> lab;
};

std::vector<Session> sessions() {
    std::ifstream in(std::string(RUBIK_SPEC_DIR) + "/fixtures/classification.txt");
    std::vector<Session> out;
    std::string line;
    while (std::getline(in, line)) {
        if (line.empty() || line[0] == '#') continue;
        std::istringstream fields(line);
        Session s;
        std::string skip, expected, samples;
        std::getline(fields, s.id, '\t');
        for (int k = 0; k < 3; ++k) std::getline(fields, skip, '\t');
        std::getline(fields, expected, '\t');
        std::getline(fields, samples, '\t');
        std::istringstream groups(expected), values(samples);
        std::string group;
        while (groups >> group) s.truth += group;
        for (auto &face : s.lab)
            for (auto &cell : face) values >> cell[0] >> cell[1] >> cell[2];
        out.push_back(s);
    }
    return out;
}

rubik_frame_analysis frame_of(const std::array<std::array<float, 3>, 9> &cells) {
    rubik_frame_analysis f{};
    f.grid_found = 1;
    for (size_t c = 0; c < 9; ++c)
        for (size_t k = 0; k < 3; ++k) f.cells[c].lab[k] = cells[c][k];
    return f;
}

// One frame per face.
rubik_status build(const std::array<std::array<std::array<float, 3>, 9>, 6> &lab, rubik_scan_state &out,
                   const std::array<int32_t, 6> &turns = {}) {
    std::array<rubik_frame_analysis, 6> frames;
    std::array<rubik_face_capture, 6> faces;
    for (size_t f = 0; f < 6; ++f) {
        frames[f] = frame_of(lab[f]);
        faces[f] = {&frames[f], 1, turns[f]};
    }
    return rubik_build_state(faces.data(), &out);
}

std::string facelets_of(const rubik_scan_state &s) { return std::string(s.facelets, RUBIK_FACELET_COUNT); }

// The cells of a face turned one quarter anticlockwise: what a capture turned that way sees.
std::array<std::array<float, 3>, 9> turned_anticlockwise(const std::array<std::array<float, 3>, 9> &cells) {
    std::array<std::array<float, 3>, 9> out;
    for (size_t r = 0; r < 3; ++r)
        for (size_t c = 0; c < 3; ++c) out[r * 3 + c] = cells[c * 3 + (2 - r)];
    return out;
}

}  // namespace

TEST_CASE("api scan: every development session builds its ground truth") {
    const auto all = sessions();
    CHECK(all.size() >= size_t{20});
    for (const auto &s : all) {
        rubik_scan_state out;
        CHECK_EQ(build(s.lab, out), RUBIK_STATUS_OK);
        CHECK_EQ(facelets_of(out), s.truth);
        CHECK_EQ(out.unresolved_count, 0u);
        CHECK_EQ(out.similar_centres, 0u);
        for (size_t k = 0; k < 6; ++k) CHECK_EQ(out.colour_counts[k], 9u);
        for (size_t k = 0; k < RUBIK_FACELET_COUNT; ++k) {
            CHECK(out.confidence[k] >= 0.0f && out.confidence[k] <= 1.0f);
            CHECK_EQ(out.hints[k], 0);
            if (k % 9 == 4) {
                CHECK(out.confidence[k] == 1.0f);
                CHECK_EQ(out.runner_up[k], out.facelets[k]);
            } else {
                CHECK(out.runner_up[k] != out.facelets[k]);
            }
        }
        rubik_validation v;
        CHECK_EQ(rubik_validate(out.facelets, RUBIK_FACELET_COUNT, &v), RUBIK_STATUS_OK);
        CHECK_EQ(v.failure_count, 0u);
    }
}

TEST_CASE("api scan: quarter_turns undoes a grid captured turned") {
    const Session s = sessions().front();
    for (int32_t turns = 1; turns <= 3; ++turns) {
        auto lab = s.lab;
        for (int k = 0; k < turns; ++k) lab[2] = turned_anticlockwise(lab[2]);  // F captured turned
        rubik_scan_state out;
        std::array<int32_t, 6> q{};
        q[2] = turns;
        CHECK_EQ(build(lab, out, q), RUBIK_STATUS_OK);
        CHECK_EQ(facelets_of(out), s.truth);
        CHECK_EQ(build(lab, out), RUBIK_STATUS_OK);  // without it the face reads turned
        CHECK(facelets_of(out) != s.truth || turns == 0);
    }
}

TEST_CASE("api scan: the same face captured twice is reported") {
    auto lab = sessions().front().lab;
    lab[2] = lab[0];  // U's frames passed as F too
    rubik_scan_state out;
    CHECK_EQ(build(lab, out), RUBIK_STATUS_OK);
    CHECK_EQ(out.similar_centres, (1u << 0) | (1u << 2));
}

TEST_CASE("api scan: frames are combined and frames without a grid ignored") {
    const Session s = sessions().front();
    std::array<std::vector<rubik_frame_analysis>, 6> frames;
    std::array<rubik_face_capture, 6> faces;
    for (size_t f = 0; f < 6; ++f) {
        frames[f] = {frame_of(s.lab[f]), rubik_frame_analysis{}, frame_of(s.lab[f])};
        frames[f][1].grid_found = 0;
        if (f == 3) {  // one wild frame on D, outvoted by the median of three good ones
            frames[f].push_back(frame_of(s.lab[f]));
            frames[f].push_back(frame_of(s.lab[(f + 1) % 6]));
        }
        faces[f] = {frames[f].data(), static_cast<uint32_t>(frames[f].size()), 0};
    }
    rubik_scan_state out;
    CHECK_EQ(rubik_build_state(faces.data(), &out), RUBIK_STATUS_OK);
    CHECK_EQ(facelets_of(out), s.truth);
}

TEST_CASE("api scan: argument checks leave the result untouched") {
    const Session s = sessions().front();
    std::array<rubik_frame_analysis, 6> frames;
    std::array<rubik_face_capture, 6> faces;
    for (size_t f = 0; f < 6; ++f) {
        frames[f] = frame_of(s.lab[f]);
        faces[f] = {&frames[f], 1, 0};
    }
    rubik_scan_state out;
    std::memset(&out, 0x5a, sizeof out);
    const rubik_scan_state before = out;
    const auto untouched = [&] { return std::memcmp(&out, &before, sizeof out) == 0; };
    CHECK_EQ(rubik_build_state(nullptr, &out), RUBIK_STATUS_INVALID_ARGUMENT);
    CHECK_EQ(rubik_build_state(faces.data(), nullptr), RUBIK_STATUS_INVALID_ARGUMENT);
    auto bad = faces;
    bad[1].frames = nullptr;
    CHECK_EQ(rubik_build_state(bad.data(), &out), RUBIK_STATUS_INVALID_ARGUMENT);
    bad = faces;
    bad[1].frame_count = 0;
    CHECK_EQ(rubik_build_state(bad.data(), &out), RUBIK_STATUS_INVALID_ARGUMENT);
    bad = faces;
    bad[1].frame_count = RUBIK_MAX_FACE_FRAMES + 1;
    CHECK_EQ(rubik_build_state(bad.data(), &out), RUBIK_STATUS_INVALID_ARGUMENT);
    bad = faces;
    bad[4].quarter_turns = 4;
    CHECK_EQ(rubik_build_state(bad.data(), &out), RUBIK_STATUS_INVALID_ARGUMENT);
    bad[4].quarter_turns = -1;
    CHECK_EQ(rubik_build_state(bad.data(), &out), RUBIK_STATUS_INVALID_ARGUMENT);
    rubik_frame_analysis empty{};
    bad = faces;
    bad[5] = {&empty, 1, 0};
    CHECK_EQ(rubik_build_state(bad.data(), &out), RUBIK_STATUS_INVALID_ARGUMENT);
    CHECK(untouched());
}

// S3-04 "done when": move one sticker's sample towards its runner-up colour's centre until it
// reads as that colour (the smallest step that flips it: a misread at the boundary, as a real
// one is), then ask for guided fixes with the scan's confidence.
TEST_CASE("api scan: a seeded misread is the top guided fix in at least 80% of cases") {
    int cases = 0, top = 0, listed = 0, no_flip = 0, deep_cases = 0, deep_top = 0;
    for (const auto &s : sessions()) {
        rubik_scan_state clean;
        CHECK_EQ(build(s.lab, clean), RUBIK_STATUS_OK);
        for (size_t f = 0; f < 6; ++f) {
            for (size_t c = 0; c < 9; ++c) {
                if (c == 4) continue;
                const size_t k = f * 9 + c;
                const size_t target = kOrder.find(clean.runner_up[k]);
                const auto &from = s.lab[f][c];
                const auto &to = s.lab[target][4];
                rubik_scan_state misread{};
                std::array<float, 3> misread_lab{};
                bool flipped = false;
                for (int step = 1; step <= 50 && !flipped; ++step) {
                    const float t = 0.02f * static_cast<float>(step);
                    auto lab = s.lab;
                    for (size_t ch = 0; ch < 3; ++ch) lab[f][c][ch] = from[ch] + t * (to[ch] - from[ch]);
                    CHECK_EQ(build(lab, misread), RUBIK_STATUS_OK);
                    flipped = misread.facelets[k] != s.truth[k];
                    misread_lab = lab[f][c];
                }
                if (!flipped) {
                    ++no_flip;
                    continue;
                }
                ++cases;
                {  // Harder: 0.2 further towards the wrong centre, so the misread is more confident.
                    rubik_scan_state deeper;
                    auto lab = s.lab;
                    float t = 0;
                    for (size_t ch = 0; ch < 3; ++ch) {
                        const float d = to[ch] - from[ch];
                        if (std::abs(d) > 1e-6f) t = (misread_lab[ch] - from[ch]) / d;
                    }
                    t = std::min(1.0f, t + 0.2f);
                    for (size_t ch = 0; ch < 3; ++ch) lab[f][c][ch] = from[ch] + t * (to[ch] - from[ch]);
                    CHECK_EQ(build(lab, deeper), RUBIK_STATUS_OK);
                    rubik_fix_result deep_fixes;
                    CHECK_EQ(rubik_suggest_fixes(deeper.facelets, RUBIK_FACELET_COUNT, deeper.confidence, &deep_fixes),
                             RUBIK_STATUS_OK);
                    ++deep_cases;
                    if (deep_fixes.fix_count > 0 &&
                        std::string(deep_fixes.fixes[0].facelets, RUBIK_FACELET_COUNT) == s.truth)
                        ++deep_top;
                }
                rubik_fix_result fixes;
                CHECK_EQ(rubik_suggest_fixes(misread.facelets, RUBIK_FACELET_COUNT, misread.confidence, &fixes),
                         RUBIK_STATUS_OK);
                for (uint32_t n = 0; n < fixes.fix_count; ++n) {
                    if (std::string(fixes.fixes[n].facelets, RUBIK_FACELET_COUNT) != s.truth) continue;
                    if (n == 0) ++top;
                    ++listed;
                    break;
                }
            }
        }
    }
    std::fprintf(stderr, "  seeded misreads: %d; top suggestion %d (%.1f%%); among the three %d; no flip %d\n",
                 cases, top, 100.0 * top / cases, listed, no_flip);
    std::fprintf(stderr, "  0.2 further past the boundary: top suggestion %d of %d (%.1f%%)\n", deep_top, deep_cases,
                 100.0 * deep_top / deep_cases);
    CHECK(cases > 500);
    CHECK(top * 100 >= cases * 80);
    CHECK(deep_top * 100 >= deep_cases * 80);
}

namespace {

rubik_status preview(const std::array<std::array<float, 3>, 9> &cells, int32_t face, const float anchors[6][3],
                     uint32_t known, rubik_face_preview &out) {
    const rubik_frame_analysis frame = frame_of(cells);
    const rubik_face_capture capture{&frame, 1, 0};
    return rubik_preview_face(&capture, face, anchors, known, &out);
}

}  // namespace

TEST_CASE("api scan: the preview with every centre known reads the ground truth") {
    for (const auto &s : sessions()) {
        float anchors[6][3];
        for (size_t f = 0; f < 6; ++f)
            for (size_t ch = 0; ch < 3; ++ch) anchors[f][ch] = s.lab[f][4][ch];
        for (int32_t f = 0; f < 6; ++f) {
            rubik_face_preview out;
            CHECK_EQ(preview(s.lab[static_cast<size_t>(f)], f, anchors, 0x3f, out), RUBIK_STATUS_OK);
            CHECK_EQ(std::string(out.letters, 9), s.truth.substr(static_cast<size_t>(f) * 9, 9));
            CHECK(out.confidence[4] == 1.0f);
            for (size_t ch = 0; ch < 3; ++ch) CHECK(out.centre_lab[ch] == anchors[f][ch]);
        }
    }
}

// Faces in capture order F R B L U D, each read against the centres captured before it. A
// sticker whose centre is not captured yet could be nearer an unseen centre (an orange sticker
// on B, with red known and orange not), so it stays unknown: the preview is never wrong.
TEST_CASE("api scan: the preview in capture order never shows a wrong letter") {
    const int32_t order[] = {2, 1, 5, 4, 0, 3};
    int letters = 0, unknown = 0, wrong = 0;
    for (const auto &s : sessions()) {
        float anchors[6][3] = {};
        uint32_t known = 0;
        for (const int32_t f : order) {
            const auto face = static_cast<size_t>(f);
            rubik_face_preview out;
            CHECK_EQ(preview(s.lab[face], f, anchors, known, out), RUBIK_STATUS_OK);
            for (size_t c = 0; c < 9; ++c) {
                const char truth = s.truth[face * 9 + c];
                const auto truth_face = static_cast<uint32_t>(kOrder.find(truth));
                const bool truth_known = (known | (1u << f)) & (1u << truth_face);
                if (out.letters[c] == '?') {
                    ++unknown;
                    CHECK(out.confidence[c] == 0.0f);
                } else if (out.letters[c] == truth) {
                    ++letters;
                } else {
                    ++wrong;
                    std::fprintf(stderr, "  wrong: %s face %d cell %zu %c for %c (its centre %s)\n", s.id.c_str(), f, c,
                                 out.letters[c], truth, truth_known ? "known" : "not known yet");
                }
            }
            for (size_t ch = 0; ch < 3; ++ch) anchors[face][ch] = out.centre_lab[ch];
            known |= 1u << f;
        }
    }
    std::fprintf(stderr, "  capture-order preview: %d right, %d unknown, %d wrong\n", letters, unknown, wrong);
    CHECK_EQ(wrong, 0);
    CHECK(letters > unknown);  // still mostly letters
}

// Cube B (stickerless) under the ceiling light: its orange is 18.4 (CIEDE2000) from red. With
// only red known it is not shown as red; once orange is known it is orange.
TEST_CASE("api scan: an orange sticker is not shown as red before the orange centre is captured") {
    std::array<std::array<float, 3>, 9> cells;
    for (auto &c : cells) c = {36.5f, -2.6f, -34.4f};  // blue face
    cells[0] = {61.41f, 52.74f, 70.24f};               // orange
    cells[1] = {43.49f, 60.88f, 49.26f};               // red
    float anchors[6][3] = {};
    const float red[3] = {44.79f, 62.79f, 51.33f}, orange[3] = {60.16f, 53.51f, 69.37f};
    for (size_t ch = 0; ch < 3; ++ch) anchors[1][ch] = red[ch];  // R captured
    rubik_face_preview out;
    CHECK_EQ(preview(cells, 5, anchors, 1u << 1, out), RUBIK_STATUS_OK);
    CHECK_EQ(out.letters[0], '?');
    CHECK_EQ(out.letters[1], 'R');
    for (size_t ch = 0; ch < 3; ++ch) anchors[4][ch] = orange[ch];  // L captured
    CHECK_EQ(preview(cells, 5, anchors, (1u << 1) | (1u << 4), out), RUBIK_STATUS_OK);
    CHECK_EQ(out.letters[0], 'L');
    CHECK_EQ(out.letters[1], 'R');
}

TEST_CASE("api scan: with only its own centre a face shows its own stickers and leaves others unknown") {
    rubik_face_preview out;
    std::array<std::array<float, 3>, 9> cells;
    for (auto &c : cells) c = {92, 0, 2};      // white
    cells[0] = {38, 12, -55};                  // blue
    CHECK_EQ(preview(cells, 0, nullptr, 0, out), RUBIK_STATUS_OK);
    CHECK_EQ(std::string(out.letters, 9), std::string("?UUUUUUUU"));
}

TEST_CASE("api scan: preview argument checks") {
    const auto cells = sessions().front().lab[0];
    const rubik_frame_analysis frame = frame_of(cells);
    const rubik_face_capture capture{&frame, 1, 0};
    const float anchors[6][3] = {};
    rubik_face_preview out;
    CHECK_EQ(rubik_preview_face(nullptr, 0, anchors, 0, &out), RUBIK_STATUS_INVALID_ARGUMENT);
    CHECK_EQ(rubik_preview_face(&capture, 0, anchors, 0, nullptr), RUBIK_STATUS_INVALID_ARGUMENT);
    CHECK_EQ(rubik_preview_face(&capture, 6, anchors, 0, &out), RUBIK_STATUS_INVALID_ARGUMENT);
    CHECK_EQ(rubik_preview_face(&capture, -1, anchors, 0, &out), RUBIK_STATUS_INVALID_ARGUMENT);
    CHECK_EQ(rubik_preview_face(&capture, 0, anchors, 0x40, &out), RUBIK_STATUS_INVALID_ARGUMENT);
    CHECK_EQ(rubik_preview_face(&capture, 0, nullptr, 1, &out), RUBIK_STATUS_INVALID_ARGUMENT);
    const rubik_frame_analysis empty{};
    const rubik_face_capture no_grid{&empty, 1, 0};
    CHECK_EQ(rubik_preview_face(&no_grid, 0, anchors, 0, &out), RUBIK_STATUS_INVALID_ARGUMENT);
    const rubik_face_capture none{&frame, 0, 0};
    CHECK_EQ(rubik_preview_face(&none, 0, anchors, 0, &out), RUBIK_STATUS_INVALID_ARGUMENT);
}

namespace {

rubik_frame_analysis framed(const std::array<std::array<float, 3>, 9> &cells, float dx = 0, float scale = 1) {
    rubik_frame_analysis f = frame_of(cells);
    const float square[4][2] = {{0.2f, 0.2f}, {0.8f, 0.2f}, {0.8f, 0.8f}, {0.2f, 0.8f}};
    for (size_t k = 0; k < 4; ++k) {
        f.corners[k][0] = 0.5f + (square[k][0] - 0.5f) * scale + dx;
        f.corners[k][1] = 0.5f + (square[k][1] - 0.5f) * scale;
    }
    return f;
}

int32_t stable(const rubik_frame_analysis &a, const rubik_frame_analysis &b) {
    int32_t out = -1;
    CHECK_EQ(rubik_frames_stable(&a, &b, &out), RUBIK_STATUS_OK);
    return out;
}

}  // namespace

// D-019: a steady hold moves the corners by at most 0.05 of the grid's side (here 0.6).
TEST_CASE("api scan: frames are stable within the calibrated corner shift and colour change") {
    const auto cells = sessions().front().lab[0];
    const auto base = framed(cells);
    CHECK_EQ(stable(base, base), 1);
    CHECK_EQ(stable(base, framed(cells, 0.6f * 0.04f)), 1);
    CHECK_EQ(stable(base, framed(cells, 0.6f * 0.06f)), 0);
    CHECK_EQ(stable(base, framed(cells, 0, 1.06f)), 1);  // corners move 0.3 * sqrt 2 * 0.06 = 0.042 of the side
    CHECK_EQ(stable(base, framed(cells, 0, 1.1f)), 0);   // 0.071 of the side
    auto shifted = cells;
    shifted[7][0] += 1.0f;  // L +1: about 1 CIEDE2000
    CHECK_EQ(stable(base, framed(shifted)), 1);
    shifted[7][0] += 4.0f;
    CHECK_EQ(stable(base, framed(shifted)), 0);
    rubik_frame_analysis none{};
    CHECK_EQ(stable(base, none), 0);
    CHECK_EQ(stable(none, base), 0);
    int32_t out;
    CHECK_EQ(rubik_frames_stable(nullptr, &base, &out), RUBIK_STATUS_INVALID_ARGUMENT);
    CHECK_EQ(rubik_frames_stable(&base, nullptr, &out), RUBIK_STATUS_INVALID_ARGUMENT);
    CHECK_EQ(rubik_frames_stable(&base, &base, nullptr), RUBIK_STATUS_INVALID_ARGUMENT);
}

TEST_CASE("api scan: the preview says when a face's centre is one already captured") {
    const Session s = sessions().front();
    float anchors[6][3] = {};
    for (size_t ch = 0; ch < 3; ++ch) {
        anchors[2][ch] = s.lab[2][4][ch];  // F captured
        anchors[1][ch] = s.lab[1][4][ch];  // R captured
    }
    rubik_face_preview out;
    CHECK_EQ(preview(s.lab[2], 5, anchors, 0x06, out), RUBIK_STATUS_OK);  // F shown again for B
    CHECK_EQ(out.same_centre_as, 1u << 2);
    CHECK_EQ(preview(s.lab[5], 5, anchors, 0x06, out), RUBIK_STATUS_OK);  // the real B
    CHECK_EQ(out.same_centre_as, 0u);
}

// ---- Centre check (D-021) ----

namespace {

rubik_centre_check centre_check(const std::array<float, 3> &centre, int32_t face, const float anchors[6][3], uint32_t known) {
    rubik_centre_check out{};
    CHECK_EQ(rubik_check_centre(centre.data(), face, anchors, known, &out), RUBIK_STATUS_OK);
    return out;
}

}  // namespace

// Every development session in capture order F R B L U D: the right face is never called wrong.
// Showing any other face not captured yet instead is caught, except red for orange (or orange
// for red) before the other one is captured.
TEST_CASE("api scan: the centre check never rejects the right face and catches wrong ones") {
    const int32_t order[] = {2, 1, 5, 4, 0, 3};
    int right = 0, unsure = 0, shown_wrong = 0, caught = 0, missed_warm = 0;
    for (const auto &s : sessions()) {
        float anchors[6][3] = {};
        uint32_t known = 0;
        for (const int32_t f : order) {
            const auto face = static_cast<size_t>(f);
            const auto own = centre_check(s.lab[face][4], f, anchors, known);
            if (own.verdict == RUBIK_CENTRE_OK) ++right;
            if (own.verdict == RUBIK_CENTRE_UNSURE) ++unsure;
            CHECK(own.verdict != RUBIK_CENTRE_WRONG);
            for (int32_t g = 0; g < 6; ++g) {
                if (g == f || (known & (1u << g))) continue;
                ++shown_wrong;
                const auto other = centre_check(s.lab[static_cast<size_t>(g)][4], f, anchors, known);
                if (other.verdict == RUBIK_CENTRE_WRONG) {
                    ++caught;
                    CHECK_EQ(other.looks_like, g);
                } else {
                    const bool warm_pair = (f == 1 && g == 4) || (f == 4 && g == 1);
                    CHECK(warm_pair);
                    if (warm_pair) ++missed_warm;
                }
            }
            for (size_t ch = 0; ch < 3; ++ch) anchors[face][ch] = s.lab[face][4][ch];
            known |= 1u << f;
        }
    }
    std::fprintf(stderr, "  centre check: right face ok %d, unsure %d; wrong face caught %d of %d (red/orange "
                 "before the other is known: %d)\n", right, unsure, caught, shown_wrong, missed_warm);
    CHECK_EQ(unsure, 0);
}

// The cube turned the wrong way at R: orange captured as R, then red shown for L.
TEST_CASE("api scan: red shown for orange after orange was captured as red is caught") {
    const std::array<float, 3> red{44.79f, 62.79f, 51.33f}, orange{60.16f, 53.51f, 69.37f};
    float anchors[6][3] = {};
    CHECK_EQ(centre_check(orange, 1, anchors, 0).verdict, RUBIK_CENTRE_OK);  // either is fine at R
    for (size_t ch = 0; ch < 3; ++ch) anchors[1][ch] = orange[ch];
    const auto at_l = centre_check(red, 4, anchors, 1u << 1);
    CHECK_EQ(at_l.verdict, RUBIK_CENTRE_WRONG);
    CHECK_EQ(at_l.looks_like, 1);
    for (size_t ch = 0; ch < 3; ++ch) anchors[1][ch] = red[ch];
    CHECK_EQ(centre_check(orange, 4, anchors, 1u << 1).verdict, RUBIK_CENTRE_OK);
}

TEST_CASE("api scan: centre check of grey or weak colours is unsure, and argument checks") {
    const float anchors[6][3] = {};
    CHECK_EQ(centre_check({50, 14, 14}, 2, anchors, 0).verdict, RUBIK_CENTRE_UNSURE);  // between white and a colour
    CHECK_EQ(centre_check({92, 0, 2}, 0, anchors, 0).verdict, RUBIK_CENTRE_OK);         // white for U
    const auto white_for_f = centre_check({92, 0, 2}, 2, anchors, 0);
    CHECK_EQ(white_for_f.verdict, RUBIK_CENTRE_WRONG);
    CHECK_EQ(white_for_f.looks_like, 0);
    rubik_centre_check out{};
    const float lab[3] = {92, 0, 2};
    CHECK_EQ(rubik_check_centre(nullptr, 0, anchors, 0, &out), RUBIK_STATUS_INVALID_ARGUMENT);
    CHECK_EQ(rubik_check_centre(lab, 6, anchors, 0, &out), RUBIK_STATUS_INVALID_ARGUMENT);
    CHECK_EQ(rubik_check_centre(lab, 0, nullptr, 1, &out), RUBIK_STATUS_INVALID_ARGUMENT);
    CHECK_EQ(rubik_check_centre(lab, 0, anchors, 0x40, &out), RUBIK_STATUS_INVALID_ARGUMENT);
    CHECK_EQ(rubik_check_centre(lab, 0, anchors, 0, nullptr), RUBIK_STATUS_INVALID_ARGUMENT);
}
