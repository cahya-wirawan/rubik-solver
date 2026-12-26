// Colour classification (S3-03, TDD §7.1 step 4). Project code.
#include "color_classification.h"

#include <algorithm>
#include <vector>
#include <cmath>

namespace rubik::vision {

namespace {

constexpr double kPi = 3.14159265358979323846;

double radians(double degrees) { return degrees * kPi / 180.0; }
double degrees(double radians_value) { return radians_value * 180.0 / kPi; }

double pow7(double x) {
    const double x2 = x * x, x3 = x2 * x;
    return x3 * x3 * x;
}

// Hue angle in degrees, 0-360; 0 for a neutral colour.
double hue(double a, double b) {
    if (a == 0 && b == 0) return 0;
    const double h = degrees(std::atan2(b, a));
    return h < 0 ? h + 360 : h;
}

double median(std::vector<double> v) {
    std::sort(v.begin(), v.end());
    const size_t n = v.size();
    return n % 2 ? v[n / 2] : 0.5 * (v[n / 2 - 1] + v[n / 2]);
}

}  // namespace

double ciede2000(const Lab &x, const Lab &y) {
    const double c1 = std::hypot(x.a, x.b), c2 = std::hypot(y.a, y.b);
    const double c_mean = 0.5 * (c1 + c2);
    const double g = 0.5 * (1 - std::sqrt(pow7(c_mean) / (pow7(c_mean) + pow7(25))));
    const double a1 = (1 + g) * x.a, a2 = (1 + g) * y.a;
    const double cp1 = std::hypot(a1, x.b), cp2 = std::hypot(a2, y.b);
    const double hp1 = hue(a1, x.b), hp2 = hue(a2, y.b);

    const double dl = y.l - x.l, dc = cp2 - cp1;
    double dh = 0;
    if (cp1 * cp2 != 0) {
        dh = hp2 - hp1;
        if (dh > 180) dh -= 360;
        else if (dh < -180) dh += 360;
    }
    const double dhh = 2 * std::sqrt(cp1 * cp2) * std::sin(radians(dh / 2));

    const double l_mean = 0.5 * (x.l + y.l), cp_mean = 0.5 * (cp1 + cp2);
    double hp_mean = hp1 + hp2;
    if (cp1 * cp2 != 0) {
        if (std::abs(hp1 - hp2) <= 180) hp_mean = 0.5 * (hp1 + hp2);
        else if (hp1 + hp2 < 360) hp_mean = 0.5 * (hp1 + hp2 + 360);
        else hp_mean = 0.5 * (hp1 + hp2 - 360);
    }
    const double t = 1 - 0.17 * std::cos(radians(hp_mean - 30)) + 0.24 * std::cos(radians(2 * hp_mean)) +
                     0.32 * std::cos(radians(3 * hp_mean + 6)) - 0.20 * std::cos(radians(4 * hp_mean - 63));
    const double d_theta = 30 * std::exp(-std::pow((hp_mean - 275) / 25, 2));
    const double rc = 2 * std::sqrt(pow7(cp_mean) / (pow7(cp_mean) + pow7(25)));
    const double sl = 1 + 0.015 * std::pow(l_mean - 50, 2) / std::sqrt(20 + std::pow(l_mean - 50, 2));
    const double sc = 1 + 0.045 * cp_mean;
    const double sh = 1 + 0.015 * cp_mean * t;
    const double rt = -std::sin(radians(2 * d_theta)) * rc;
    const double tl = dl / sl, tc = dc / sc, th = dhh / sh;
    return std::sqrt(std::max(0.0, tl * tl + tc * tc + th * th + rt * tc * th));
}

bool combine_frames(const std::vector<rubik_frame_analysis> &frames, FaceSamples &out) {
    std::vector<const rubik_frame_analysis *> found;
    for (const auto &f : frames)
        if (f.grid_found) found.push_back(&f);
    if (found.empty()) return false;
    for (size_t cell = 0; cell < RUBIK_GRID_CELLS; ++cell) {
        std::array<std::vector<double>, 3> channel;
        for (const auto *f : found)
            for (size_t k = 0; k < 3; ++k) channel[k].push_back(static_cast<double>(f->cells[cell].lab[k]));
        out[cell] = {median(channel[0]), median(channel[1]), median(channel[2])};
    }
    return true;
}

std::optional<FrameChange> frame_change(const rubik_frame_analysis &previous, const rubik_frame_analysis &current) {
    if (!previous.grid_found || !current.grid_found) return std::nullopt;
    const double side = std::hypot(previous.corners[1][0] - previous.corners[0][0],
                                   previous.corners[1][1] - previous.corners[0][1]);
    if (!(side > 0)) return std::nullopt;
    FrameChange change;
    for (size_t k = 0; k < 4; ++k) {
        const double moved = std::hypot(current.corners[k][0] - previous.corners[k][0],
                                        current.corners[k][1] - previous.corners[k][1]);
        change.corner_shift = std::max(change.corner_shift, moved / side);
    }
    for (size_t c = 0; c < RUBIK_GRID_CELLS; ++c) {
        const Lab a{previous.cells[c].lab[0], previous.cells[c].lab[1], previous.cells[c].lab[2]};
        const Lab b{current.cells[c].lab[0], current.cells[c].lab[1], current.cells[c].lab[2]};
        change.colour_change = std::max(change.colour_change, ciede2000(a, b));
    }
    return change;
}

bool frames_stable(const rubik_frame_analysis &previous, const rubik_frame_analysis &current,
                   const StabilityLimits &limits) {
    const auto change = frame_change(previous, current);
    return change && change->corner_shift <= limits.max_corner_shift &&
           change->colour_change <= limits.max_colour_change;
}

FaceSamples rotate_clockwise(const FaceSamples &face, int quarter_turns) {
    FaceSamples out = face;
    for (int turn = 0; turn < ((quarter_turns % 4) + 4) % 4; ++turn) {
        const FaceSamples before = out;
        // Clockwise: the new row r, column c is the old row 2 - c, column r.
        for (size_t r = 0; r < 3; ++r)
            for (size_t c = 0; c < 3; ++c) out[r * 3 + c] = before[(2 - c) * 3 + r];
    }
    return out;
}

CubeReading classify(const std::array<FaceSamples, 6> &faces, const ClassifierLimits &limits) {
    constexpr size_t kCentre = RUBIK_GRID_CELLS / 2;
    CubeReading reading;
    for (size_t i = 0; i < 6; ++i)
        for (size_t j = i + 1; j < 6; ++j)
            if (ciede2000(faces[i][kCentre], faces[j][kCentre]) < limits.similar_centres)
                reading.similar_centre[i] = reading.similar_centre[j] = true;
    for (size_t face = 0; face < 6; ++face) {
        for (size_t cell = 0; cell < RUBIK_GRID_CELLS; ++cell) {
            StickerReading &s = reading.stickers[face][cell];
            if (cell == kCentre) {
                s.colour = static_cast<int>(face);
                s.confidence = 1;
                s.resolved = true;
            } else {
                std::array<std::pair<double, int>, 6> d;
                for (size_t c = 0; c < 6; ++c) d[c] = {ciede2000(faces[face][cell], faces[c][kCentre]), static_cast<int>(c)};
                std::sort(d.begin(), d.end());
                s.colour = d[0].second;
                s.runner_up = d[1].second;
                s.distance = d[0].first;
                s.runner_up_distance = d[1].first;
                s.confidence = d[1].first > 0 ? 1 - d[0].first / d[1].first : 0;
                s.resolved = s.confidence >= limits.min_confidence && s.distance <= limits.max_distance;
            }
            if (s.resolved) ++reading.counts[static_cast<size_t>(s.colour)];
            else ++reading.unresolved;
        }
    }
    return reading;
}

std::array<StickerReading, RUBIK_GRID_CELLS> classify_tentative(const FaceSamples &samples, size_t face,
                                                                 const std::array<std::optional<Lab>, 6> &anchors,
                                                                 const ClassifierLimits &limits) {
    constexpr size_t kCentre = RUBIK_GRID_CELLS / 2;
    size_t known = 0;
    for (size_t c = 0; c < 6; ++c) known += c == face || anchors[c] ? 1 : 0;
    std::array<StickerReading, RUBIK_GRID_CELLS> out;
    for (size_t cell = 0; cell < RUBIK_GRID_CELLS; ++cell) {
        StickerReading &s = out[cell];
        if (cell == kCentre) {
            s.colour = static_cast<int>(face);
            s.confidence = 1;
            s.resolved = true;
            continue;
        }
        std::vector<std::pair<double, int>> d;
        for (size_t c = 0; c < 6; ++c) {
            const std::optional<Lab> anchor = c == face ? std::optional<Lab>(samples[kCentre]) : anchors[c];
            if (anchor) d.emplace_back(ciede2000(samples[cell], *anchor), static_cast<int>(c));
        }
        std::sort(d.begin(), d.end());
        s.colour = d[0].second;
        s.distance = d[0].first;
        s.runner_up = d.size() > 1 ? d[1].second : -1;
        s.runner_up_distance = std::min(d.size() > 1 ? d[1].first : limits.max_distance, limits.max_distance);
        // A centre not captured yet may be the right one: an orange sticker on B, with red
        // known and orange not, must not show as red.
        if (known < 6) s.runner_up_distance = std::min(s.runner_up_distance, std::max(0.0, limits.centre_gap - s.distance));
        s.confidence = s.runner_up_distance > 0 ? std::max(0.0, 1 - s.distance / s.runner_up_distance) : 0;
        s.resolved = s.confidence >= limits.min_confidence && s.distance <= limits.max_distance;
    }
    return out;
}

namespace {

constexpr size_t kWhite = 0, kRed = 1, kGreen = 2, kYellow = 3, kOrange = 4, kBlue = 5;
constexpr int kWarm = -2, kUnknown = -1;

double hue_degrees(const Lab &c) {
    double h = std::atan2(c.b, c.a) * 180.0 / 3.14159265358979323846;  // -180 to 180
    if (h < 0) h += 360;
    return h;
}

// The warm band wraps past 0: hues from 330 count as negative there.
double warm_hue(const Lab &c) {
    const double h = hue_degrees(c);
    return h >= 300 ? h - 360 : h;
}

int colour_family(const Lab &c, const CentreLimits &limits) {
    const double chroma = std::hypot(c.a, c.b);
    if (chroma < limits.white_chroma) return static_cast<int>(kWhite);
    if (chroma < limits.colour_chroma) return kUnknown;
    const double h = hue_degrees(c), w = warm_hue(c);
    if (w >= limits.warm_from && w < limits.warm_to) return kWarm;
    if (h >= limits.yellow_from && h < limits.yellow_to) return static_cast<int>(kYellow);
    if (h >= limits.green_from && h < limits.green_to) return static_cast<int>(kGreen);
    if (h >= limits.blue_from && h < limits.blue_to) return static_cast<int>(kBlue);
    return kUnknown;
}

}  // namespace

CentreCheck check_centre(const Lab &centre, size_t face, const std::array<std::optional<Lab>, 6> &known,
                         const CentreLimits &limits) {
    CentreCheck out;
    const int family = colour_family(centre, limits);
    if (family == kUnknown) return out;
    const bool warm_face = face == kRed || face == kOrange;
    if (family == kWarm && warm_face) {
        const size_t other = face == kRed ? kOrange : kRed;
        if (!known[other]) {
            out.verdict = CentreVerdict::ok;
            return out;
        }
        // Orange's hue is above red's: how much this centre is on its own side of the other.
        const double order = face == kOrange ? warm_hue(centre) - warm_hue(*known[other])
                                             : warm_hue(*known[other]) - warm_hue(centre);
        if (order > limits.warm_margin) {
            out.verdict = CentreVerdict::ok;
        } else if (order < -limits.warm_margin) {
            out.verdict = CentreVerdict::wrong;
            out.looks_like = static_cast<int>(other);
        }
        return out;
    }
    if (family == static_cast<int>(face)) {
        out.verdict = CentreVerdict::ok;
        return out;
    }
    out.verdict = CentreVerdict::wrong;
    out.looks_like = family == kWarm ? static_cast<int>(warm_hue(centre) < limits.warm_split ? kRed : kOrange) : family;
    return out;
}

}  // namespace rubik::vision
