// Colour classification (S3-03): CIEDE2000 against the published test pairs, the classifier on
// the development recordings' combined samples (spec/fixtures/classification.txt, the TDD §10.1
// accuracy target), and hand-made cases for confidence, unresolved readings and combining frames.
#include <array>
#include <cmath>
#include <fstream>
#include <sstream>
#include <string>
#include <vector>

#include "check.h"
#include "color_classification.h"

using rubik::vision::classify;
using rubik::vision::ClassifierLimits;
using rubik::vision::combine_frames;
using rubik::vision::CubeReading;
using rubik::vision::FaceSamples;
using rubik::vision::Lab;

namespace {

const std::string kOrder = "URFDLB";

std::vector<std::string> data_lines(const std::string &name) {
    std::ifstream in(std::string(RUBIK_SPEC_DIR) + "/fixtures/" + name);
    std::vector<std::string> lines;
    std::string line;
    while (std::getline(in, line))
        if (!line.empty() && line[0] != '#') lines.push_back(line);
    return lines;
}

// Six faces of uniform colour (each face's nine cells equal to its centre).
std::array<FaceSamples, 6> uniform_faces(const std::array<Lab, 6> &centres) {
    std::array<FaceSamples, 6> faces;
    for (size_t f = 0; f < 6; ++f) faces[f].fill(centres[f]);
    return faces;
}

// A plausible physical palette, URFDLB = white, red, green, yellow, orange, blue.
const std::array<Lab, 6> kPalette = {Lab{92, -1, 3}, Lab{45, 60, 40}, Lab{60, -55, 35},
                                     Lab{85, -5, 80}, Lab{62, 45, 65}, Lab{40, 10, -55}};

}  // namespace

TEST_CASE("colour: CIEDE2000 matches the published test pairs") {
    const auto lines = data_lines("ciede2000.txt");
    CHECK_EQ(lines.size(), size_t{34});
    for (const auto &line : lines) {
        std::istringstream in(line);
        Lab x, y;
        double expected = 0;
        in >> x.l >> x.a >> x.b >> y.l >> y.a >> y.b >> expected;
        CHECK(std::abs(rubik::vision::ciede2000(x, y) - expected) < 0.00005);
        CHECK(std::abs(rubik::vision::ciede2000(y, x) - expected) < 0.00005);  // symmetric
    }
}

TEST_CASE("colour: every development session reads exactly (TDD §10.1 target)") {
    const auto lines = data_lines("classification.txt");
    CHECK(lines.size() >= size_t{20});
    int exact = 0;
    for (const auto &line : lines) {
        std::istringstream in(line);
        std::string session, cube, kind, lighting;
        std::getline(in, session, '\t');
        std::getline(in, cube, '\t');
        std::getline(in, kind, '\t');
        std::getline(in, lighting, '\t');
        std::string expected_field, samples_field;
        std::getline(in, expected_field, '\t');
        std::getline(in, samples_field, '\t');
        std::istringstream groups(expected_field), samples(samples_field);
        std::array<std::string, 6> expected;
        std::array<FaceSamples, 6> faces;
        for (size_t f = 0; f < 6; ++f) {
            groups >> expected[f];
            for (auto &cell : faces[f]) samples >> cell.l >> cell.a >> cell.b;
        }
        CHECK(static_cast<bool>(samples));
        const CubeReading r = classify(faces);
        bool all = r.unresolved == 0;
        for (size_t f = 0; f < 6; ++f) {
            for (size_t c = 0; c < 9; ++c) {
                const auto &s = r.stickers[f][c];
                const char got = s.resolved ? kOrder[static_cast<size_t>(s.colour)] : '?';
                if (got != expected[f][c]) {
                    all = false;
                    std::fprintf(stderr, "  %s %c%zu: expected %c, read %c (confidence %.2f)\n", session.c_str(),
                                 kOrder[f], c, expected[f][c], got, s.confidence);
                }
            }
        }
        if (all) ++exact;
        int total = 0;
        for (int n : r.counts) total += n;
        CHECK_EQ(total + r.unresolved, 54);
    }
    // The target is at least 95% exact; the development recordings are all exact today.
    CHECK_EQ(exact, static_cast<int>(lines.size()));
}

TEST_CASE("colour: centres read as their own face with full confidence") {
    const CubeReading r = classify(uniform_faces(kPalette));
    for (size_t f = 0; f < 6; ++f) {
        CHECK_EQ(r.stickers[f][4].colour, static_cast<int>(f));
        CHECK(r.stickers[f][4].resolved);
        CHECK(r.stickers[f][4].confidence == 1.0);
        for (size_t c = 0; c < 9; ++c) CHECK_EQ(r.stickers[f][c].colour, static_cast<int>(f));
    }
    for (int n : r.counts) CHECK_EQ(n, 9);
    CHECK_EQ(r.unresolved, 0);
}

TEST_CASE("colour: a sticker halfway between two centres is unresolved, never guessed") {
    auto faces = uniform_faces(kPalette);
    // Between red (R) and orange (L), placed on the U face.
    faces[0][0] = Lab{(45 + 62) / 2.0, (60 + 45) / 2.0, (40 + 65) / 2.0};
    const CubeReading r = classify(faces);
    const auto &s = r.stickers[0][0];
    CHECK(!s.resolved);
    CHECK(s.confidence < ClassifierLimits{}.min_confidence);
    CHECK((s.colour == 1 && s.runner_up == 4) || (s.colour == 4 && s.runner_up == 1));
    CHECK_EQ(r.unresolved, 1);
    CHECK_EQ(r.counts[0], 8);
}

TEST_CASE("colour: a sticker far from every centre is unresolved") {
    auto faces = uniform_faces(kPalette);
    faces[2][8] = Lab{20, 0, 0};  // nearly black: a shadow or a missing sticker
    const CubeReading r = classify(faces);
    CHECK(r.stickers[2][8].distance > ClassifierLimits{}.max_distance);
    CHECK(!r.stickers[2][8].resolved);
    CHECK_EQ(r.unresolved, 1);
}

TEST_CASE("colour: confidence grows with the margin to the runner-up") {
    auto faces = uniform_faces(kPalette);
    faces[0][1] = Lab{47, 58, 44};  // red, slightly towards orange
    faces[0][2] = Lab{52, 54, 52};  // red, further towards orange
    const CubeReading r = classify(faces);
    CHECK_EQ(r.stickers[0][1].colour, 1);
    CHECK(r.stickers[0][1].confidence > r.stickers[0][2].confidence);
    CHECK(r.stickers[0][1].resolved);
}

TEST_CASE("colour: frames are combined per cell by the median, ignoring frames without a grid") {
    std::vector<rubik_frame_analysis> frames(4);
    for (size_t k = 0; k < frames.size(); ++k) {
        frames[k] = rubik_frame_analysis{};
        frames[k].grid_found = 1;
        for (auto &cell : frames[k].cells) {
            cell.lab[0] = 50.0f + static_cast<float>(k);
            cell.lab[1] = 10;
            cell.lab[2] = -10;
        }
    }
    frames[3].cells[0].lab[1] = 90;  // one outlier frame on one cell
    frames.push_back(rubik_frame_analysis{});  // no grid: zeros, must be ignored
    FaceSamples out;
    CHECK(combine_frames(frames, out));
    CHECK(std::abs(out[0].l - 51.5) < 1e-6);  // median of 50, 51, 52, 53
    CHECK(std::abs(out[0].a - 10) < 1e-6);    // the outlier does not move it
    CHECK(std::abs(out[8].b + 10) < 1e-6);
    CHECK(!combine_frames({rubik_frame_analysis{}}, out));
}
