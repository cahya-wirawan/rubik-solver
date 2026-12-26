// Colour classification (S3-03, TDD §7.1 step 4). Project code.
//
// The six centre samples are the palette: each sticker takes the colour of the centre it is
// nearest to in CIEDE2000, with a confidence from how much nearer that centre is than the
// runner-up. Readings that are too far from every centre or too close to two are unresolved,
// never guessed (TDD §7.1 steps 4 and 5). Centre cells are already sampled on a ring around
// any logo by the frame analysis (frame_analysis.cpp), so a logo does not shift the palette.
// Method and limits: D-018.
#pragma once

#include "rubik/rubik.h"

#include <array>
#include <optional>
#include <cstddef>
#include <vector>

namespace rubik::vision {

struct Lab {
    double l = 0, a = 0, b = 0;
};

// CIEDE2000 colour difference (CIE 142-2001; Sharma, Wu and Dalal 2005), kL = kC = kH = 1.
// Checked against the published test pairs in spec/fixtures/ciede2000.txt.
double ciede2000(const Lab &x, const Lab &y);

// One face's nine samples, row-major as the upright image shows the face (rubik_frame_analysis
// order). Which face it is comes from the capture order, not from the colours.
using FaceSamples = std::array<Lab, RUBIK_GRID_CELLS>;

// A robust sample per cell across several frames of the same face: the median of each
// channel over the frames whose grid was found (TDD §7.1 step 2). False if none was.
bool combine_frames(const std::vector<rubik_frame_analysis> &frames, FaceSamples &out);

// When a reading is left unresolved. Chosen on the development recordings (D-018).
struct ClassifierLimits {
    double min_confidence = 0.2;  // 1 - nearest / runner-up distance below this: too close to call
    double max_distance = 25.0;   // CIEDE2000 to the nearest centre above this: matches no centre
    // Two centres closer than this are probably the same face captured twice. Different
    // centres on the development recordings are at least 10.7 apart (red and orange).
    double similar_centres = 5.0;
    // The closest two different centres can be (the 10.7 above). While a centre is not
    // captured yet, a sticker at distance d from the nearest known centre could be as close as
    // centre_gap - d to the unseen one, so classify_tentative counts that as a runner-up.
    double centre_gap = 10.7;
};

struct StickerReading {
    int colour = -1;     // index of the nearest centre's face, 0-5 in the caller's face order
    int runner_up = -1;  // the next nearest
    double distance = 0;            // CIEDE2000 to the nearest centre
    double runner_up_distance = 0;  // to the runner-up
    double confidence = 0;  // 1 - distance / runner_up_distance: 0 a tie, towards 1 clear
    bool resolved = false;  // confident enough and close enough (ClassifierLimits)
};

struct CubeReading {
    // Per face in the caller's order, per cell as in FaceSamples. Centres read as their own
    // face with confidence 1.
    std::array<std::array<StickerReading, RUBIK_GRID_CELLS>, 6> stickers;
    std::array<int, 6> counts{};  // resolved stickers per colour, centres included
    int unresolved = 0;
    std::array<bool, 6> similar_centre{};  // this face's centre is within similar_centres of another's
};

// Tentative reading of one face while the palette is incomplete (TDD §7.1 step 4: preview
// tentative colours while scanning). `anchors[k]` is face k's centre sample if known. The
// face itself is `face`, its anchor its own centre cell. Each cell takes the nearest known
// anchor; the runner-up distance is capped at max_distance, so with one anchor a cell
// within it reads as that colour, and nothing farther does. While a centre is unknown, the
// runner-up is also capped at centre_gap minus the distance (an unseen centre could be that
// close), so a colour is shown only when no unseen centre could be nearer. Unresolved as in
// classify.
std::array<StickerReading, RUBIK_GRID_CELLS> classify_tentative(const FaceSamples &samples, size_t face,
                                                                 const std::array<std::optional<Lab>, 6> &anchors,
                                                                 const ClassifierLimits &limits = {});

// Centre check against the default colour scheme (D-021): U white, R red, F green, D yellow,
// L orange, B blue (faces 0-5, URFDLB). Calibrated on the development recordings' centres:
// white chroma at most 13.1, the colours at least 28.9; hue red 31-41, orange 45-60, yellow
// 83-117, green 134-152, blue 253-297, and orange's hue above red's by at least 9 in every
// session.
struct CentreLimits {
    double white_chroma = 18;   // below: white
    double colour_chroma = 24;  // from here: a colour, told by hue; between: unsure
    // Hue bands (degrees). Outside every band: unsure. Red and orange share one band.
    double warm_from = -30, warm_to = 68;
    double yellow_from = 74, yellow_to = 124;
    double green_from = 128, green_to = 215;
    double blue_from = 225, blue_to = 325;
    double warm_split = 43;     // only to name a warm centre on another face: red below
    double warm_margin = 3;     // red/orange hue order closer than this: unsure
};

enum class CentreVerdict { ok, unsure, wrong };

struct CentreCheck {
    CentreVerdict verdict = CentreVerdict::unsure;
    int looks_like = -1;  // for wrong: the face whose default colour it has
};

CentreCheck check_centre(const Lab &centre, size_t face, const std::array<std::optional<Lab>, 6> &known,
                         const CentreLimits &limits = {});

// Auto-capture stability (D-019): the largest corner movement between consecutive frames as a
// fraction of the grid's side, and the largest cell colour change in CIEDE2000.
struct StabilityLimits {
    double max_corner_shift = 0.05;  // steady holds: 97% of frame pairs within it, p95 0.039
    double max_colour_change = 2.0;  // steady holds: at most 0.61
};

// How much a frame changed since the previous one: the largest corner movement as a fraction
// of the previous grid's top side, and the largest cell colour change in CIEDE2000. Empty
// unless both frames found a grid.
struct FrameChange {
    double corner_shift = 0;
    double colour_change = 0;
};
std::optional<FrameChange> frame_change(const rubik_frame_analysis &previous, const rubik_frame_analysis &current);

// True if both frames found a grid and they agree within `limits`.
bool frames_stable(const rubik_frame_analysis &previous, const rubik_frame_analysis &current,
                   const StabilityLimits &limits = {});

// Turns a face's grid `quarter_turns` clockwise (as seen from outside the face).
FaceSamples rotate_clockwise(const FaceSamples &face, int quarter_turns);

// Classifies all 54 stickers against the six faces' centre samples.
CubeReading classify(const std::array<FaceSamples, 6> &faces, const ClassifierLimits &limits = ClassifierLimits{});

}  // namespace rubik::vision
