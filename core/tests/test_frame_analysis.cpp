// Frame analysis (S3-02): the fixtures in spec/fixtures/frames.txt, rendered here with known
// ground truth, stored the way a camera stores frames, and checked through the C API.
#include <opencv2/core.hpp>
#include <opencv2/imgproc.hpp>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdlib>
#include <fstream>
#include <map>
#include <sstream>
#include <string>
#include <vector>

#include "check.h"
#include "frame_analysis.h"
#include "rubik/rubik.h"

namespace {

constexpr double kPi = 3.14159265358979323846;

// Sticker colours as a camera might see them (BGR, 0-1).
cv::Vec3f palette(char c) {
    switch (c) {
        case 'W': return {0.90f, 0.90f, 0.88f};
        case 'Y': return {0.10f, 0.82f, 0.92f};
        case 'R': return {0.12f, 0.10f, 0.72f};
        case 'O': return {0.08f, 0.42f, 0.95f};
        case 'B': return {0.70f, 0.28f, 0.05f};
        case 'G': return {0.25f, 0.62f, 0.08f};
        default: return {0, 0, 0};
    }
}

struct Fixture {
    std::string label;
    std::map<std::string, std::string> values;

    std::string get(const std::string &key, const std::string &fallback) const {
        const auto it = values.find(key);
        return it == values.end() ? fallback : it->second;
    }
    double number(const std::string &key, double fallback) const { return std::stod(get(key, std::to_string(fallback))); }
    std::vector<double> numbers(const std::string &key, const std::string &fallback) const {
        std::vector<double> out;
        std::stringstream in(get(key, fallback));
        std::string part;
        while (std::getline(in, part, ',')) out.push_back(std::stod(part));
        return out;
    }
};

std::vector<Fixture> load_fixtures() {
    std::ifstream in(std::string(RUBIK_SPEC_DIR) + "/fixtures/frames.txt");
    std::vector<Fixture> fixtures;
    std::string line;
    while (std::getline(in, line)) {
        if (line.empty() || line[0] == '#') continue;
        std::stringstream fields(line);
        Fixture f;
        fields >> f.label;
        std::string token;
        while (fields >> token) {
            const auto eq = token.find('=');
            f.values[token.substr(0, eq)] = token.substr(eq + 1);
        }
        fixtures.push_back(f);
    }
    return fixtures;
}

struct Scene {
    cv::Mat bgr;                     // upright, CV_32FC3
    std::vector<cv::Point2d> corners;  // face corners TL TR BR BL in the face's own orientation
    std::string face;                // as the face shows, before the in-plane rotation
};

// Homography from the unit square of the face to the image: a square turned by tilt (about
// the horizontal axis), pan (vertical) and angle (in-plane), seen by a pinhole camera.
cv::Matx33d face_to_image(const Fixture &f, cv::Rect2d guide) {
    const double size = f.number("size", 0.78) * std::min(guide.width, guide.height);
    const auto shift = f.numbers("shift", "0,0");
    const double tilt = f.number("tilt", 0) * kPi / 180, pan = f.number("pan", 0) * kPi / 180;
    const double angle = f.number("angle", 0) * kPi / 180;
    const double focal = 1.6 * std::max(guide.width, guide.height), depth = focal;
    const cv::Point2d centre(guide.x + guide.width / 2 + shift[0] * guide.width,
                             guide.y + guide.height / 2 + shift[1] * guide.height);
    std::vector<cv::Point2f> src, dst;
    for (const auto &corner : std::vector<cv::Point2d>{{0, 0}, {1, 0}, {1, 1}, {0, 1}}) {
        double x = (corner.x - 0.5) * size, y = (corner.y - 0.5) * size, z = 0;
        const double y1 = y * std::cos(tilt) - z * std::sin(tilt), z1 = y * std::sin(tilt) + z * std::cos(tilt);
        const double x2 = x * std::cos(pan) + z1 * std::sin(pan), z2 = -x * std::sin(pan) + z1 * std::cos(pan);
        const double x3 = x2 * std::cos(angle) - y1 * std::sin(angle), y3 = x2 * std::sin(angle) + y1 * std::cos(angle);
        const double s = focal / (depth + z2);
        src.emplace_back(static_cast<float>(corner.x), static_cast<float>(corner.y));
        dst.emplace_back(static_cast<float>(centre.x + x3 * s), static_cast<float>(centre.y + y3 * s));
    }
    return cv::Matx33d(cv::getPerspectiveTransform(src, dst));
}

cv::Point2d project(const cv::Matx33d &h, double x, double y) {
    const cv::Vec3d p = h * cv::Vec3d(x, y, 1);
    return {p[0] / p[2], p[1] / p[2]};
}

void fill(cv::Mat &image, const cv::Matx33d &h, double x0, double y0, double x1, double y1, cv::Vec3f colour) {
    std::vector<cv::Point> poly;
    for (const auto &p : std::vector<cv::Point2d>{{x0, y0}, {x1, y0}, {x1, y1}, {x0, y1}}) {
        const cv::Point2d q = project(h, p.x, p.y);
        poly.emplace_back(static_cast<int>(std::lround(q.x * 16)), static_cast<int>(std::lround(q.y * 16)));
    }
    cv::fillConvexPoly(image, poly, cv::Scalar(colour[0], colour[1], colour[2]), cv::LINE_AA, 4);
}

cv::Rect2d guide_rect(const Fixture &f, int width, int height) {
    auto roi = f.numbers("roi", "0.1,0.2,0.8,0.6");
    if (roi[2] <= 0 || roi[3] <= 0) roi = {0, 0, 1, 1};
    return {roi[0] * width, roi[1] * height, roi[2] * width, roi[3] * height};
}

Scene render(const Fixture &f) {
    const auto size = f.get("image", "480x640");
    const int width = std::stoi(size.substr(0, size.find('x'))), height = std::stoi(size.substr(size.find('x') + 1));
    Scene scene;
    scene.bgr = cv::Mat(height, width, CV_32FC3);
    // Background: a soft gradient, or random coloured rectangles.
    for (int y = 0; y < height; ++y) {
        for (int x = 0; x < width; ++x) {
            const float g = 0.42f + 0.12f * static_cast<float>(x + y) / static_cast<float>(width + height);
            scene.bgr.at<cv::Vec3f>(y, x) = cv::Vec3f(g, g * 0.98f, g * 0.95f);
        }
    }
    cv::RNG rng(0x5eed);
    if (f.get("busy", "0") == "1") {
        for (int k = 0; k < 40; ++k) {
            const int x = rng.uniform(0, width), y = rng.uniform(0, height);
            const int w = rng.uniform(10, 70), h = rng.uniform(10, 70);
            cv::rectangle(scene.bgr, cv::Rect(x, y, w, h),
                          cv::Scalar(rng.uniform(0.0, 1.0), rng.uniform(0.0, 1.0), rng.uniform(0.0, 1.0)), cv::FILLED);
        }
    }
    const cv::Rect2d guide = guide_rect(f, width, height);
    scene.face = f.get("face", "WRGYBOWRG");
    if (scene.face != "none") {
        const cv::Matx33d h = face_to_image(f, guide);
        fill(scene.bgr, h, -0.015, -0.015, 1.015, 1.015, cv::Vec3f(0.06f, 0.06f, 0.06f));  // cube body
        constexpr double gap = 0.05;
        for (int row = 0; row < 3; ++row) {
            for (int col = 0; col < 3; ++col) {
                fill(scene.bgr, h, (col + gap) / 3, (row + gap) / 3, (col + 1 - gap) / 3, (row + 1 - gap) / 3,
                     palette(scene.face[static_cast<size_t>(row * 3 + col)]));
            }
        }
        if (f.get("logo", "0") == "1") {
            // A white disc with a dark mark on the centre sticker.
            const cv::Point2d c = project(h, 0.5, 0.5), edge = project(h, 0.5 + 0.1, 0.5);
            const double r = std::hypot(edge.x - c.x, edge.y - c.y);
            cv::circle(scene.bgr, cv::Point(static_cast<int>(c.x), static_cast<int>(c.y)), static_cast<int>(r),
                       cv::Scalar(0.92, 0.92, 0.92), cv::FILLED, cv::LINE_AA);
            cv::circle(scene.bgr, cv::Point(static_cast<int>(c.x), static_cast<int>(c.y)), static_cast<int>(r * 0.5),
                       cv::Scalar(0.1, 0.1, 0.1), cv::FILLED, cv::LINE_AA);
        }
        for (const auto &p : std::vector<cv::Point2d>{{0, 0}, {1, 0}, {1, 1}, {0, 1}}) {
            scene.corners.push_back(project(h, p.x, p.y));
        }
    }
    if (f.values.count("glare")) {
        const auto g = f.numbers("glare", "0.5,0.5,0.1");
        const double side = std::min(guide.width, guide.height);
        const cv::Point2d centre(guide.x + g[0] * guide.width, guide.y + g[1] * guide.height);
        const double radius = g[2] * side;
        for (int y = 0; y < height; ++y) {
            for (int x = 0; x < width; ++x) {
                const double d = std::hypot(x - centre.x, y - centre.y) / radius;
                const float add = static_cast<float>(1.2 * std::exp(-d * d * 0.5));
                cv::Vec3f &p = scene.bgr.at<cv::Vec3f>(y, x);
                for (int ch = 0; ch < 3; ++ch) p[ch] = std::min(1.0f, p[ch] + add);
            }
        }
    }
    scene.bgr *= f.number("light", 1.0);
    const double blur = f.number("blur", 0);
    if (blur > 0) cv::GaussianBlur(scene.bgr, scene.bgr, cv::Size(), blur);
    cv::Mat noise(scene.bgr.size(), CV_32FC3);
    rng.fill(noise, cv::RNG::NORMAL, 0.0, 0.01);
    scene.bgr += noise;
    cv::min(cv::max(scene.bgr, 0.0), 1.0, scene.bgr);
    return scene;
}

// The frame as a camera would hand it over, with its backing bytes.
struct StoredFrame {
    rubik_frame frame{};
    std::vector<uint8_t> bytes[3];
};

StoredFrame store(const Fixture &f, const cv::Mat &upright) {
    // analysis: upright = mirror(rotate_cw(stored)), so stored = rotate_ccw(mirror(upright)).
    cv::Mat image;
    upright.convertTo(image, CV_8UC3, 255.0);
    if (f.get("mirror", "0") == "1") cv::flip(image, image, 1);
    const int rotation = std::stoi(f.get("rotation", "0"));
    if (rotation == 90) cv::rotate(image, image, cv::ROTATE_90_COUNTERCLOCKWISE);
    if (rotation == 180) cv::rotate(image, image, cv::ROTATE_180);
    if (rotation == 270) cv::rotate(image, image, cv::ROTATE_90_CLOCKWISE);
    const int width = image.cols, height = image.rows, pad = std::stoi(f.get("pad", "0"));
    const std::string format = f.get("format", "bgra");

    StoredFrame s;
    rubik_frame &fr = s.frame;
    fr.width = width;
    fr.height = height;
    fr.rotation = rotation;
    fr.mirrored = f.get("mirror", "0") == "1";
    const auto roi = f.numbers("roi", "0.1,0.2,0.8,0.6");
    fr.roi_x = static_cast<float>(roi[0]);
    fr.roi_y = static_cast<float>(roi[1]);
    fr.roi_width = static_cast<float>(roi[2]);
    fr.roi_height = static_cast<float>(roi[3]);
    if (format == "bgra" || format == "rgba") {
        fr.format = format == "bgra" ? RUBIK_PIXEL_FORMAT_BGRA8 : RUBIK_PIXEL_FORMAT_RGBA8;
        const int stride = width * 4 + pad;
        s.bytes[0].assign(static_cast<size_t>(stride * height), 0);
        for (int y = 0; y < height; ++y) {
            for (int x = 0; x < width; ++x) {
                const cv::Vec3b p = image.at<cv::Vec3b>(y, x);
                uint8_t *q = &s.bytes[0][static_cast<size_t>(y * stride + x * 4)];
                q[0] = format == "bgra" ? p[0] : p[2];
                q[1] = p[1];
                q[2] = format == "bgra" ? p[2] : p[0];
                q[3] = 255;
            }
        }
        fr.planes[0] = {s.bytes[0].data(), s.bytes[0].size(), stride, 4};
        return s;
    }
    // YUV 4:2:0, encoded independently of the core's decoder (Kr/Kb form of the matrices).
    fr.format = RUBIK_PIXEL_FORMAT_YUV420;
    const bool full = f.get("range", "video") == "full", bt709 = f.get("matrix", "601") == "709";
    fr.range = full ? RUBIK_YUV_RANGE_FULL : RUBIK_YUV_RANGE_VIDEO;
    fr.matrix = bt709 ? RUBIK_YUV_MATRIX_BT709 : RUBIK_YUV_MATRIX_BT601;
    const double kr = bt709 ? 0.2126 : 0.299, kb = bt709 ? 0.0722 : 0.114, kg = 1 - kr - kb;
    const auto quant = [&](double v, bool chroma) {
        const double q = chroma ? 128 + v * (full ? 255 : 224) : (full ? v * 255 : 16 + v * 219);
        return static_cast<uint8_t>(std::clamp(std::lround(q), 0L, 255L));
    };
    const int cw = (width + 1) / 2, ch = (height + 1) / 2;
    std::vector<double> cb_sum(static_cast<size_t>(cw * ch), 0), cr_sum(cb_sum.size(), 0), n(cb_sum.size(), 0);
    const int y_stride = width + pad;
    s.bytes[0].assign(static_cast<size_t>(y_stride * height), 0);
    for (int y = 0; y < height; ++y) {
        for (int x = 0; x < width; ++x) {
            const cv::Vec3b p = image.at<cv::Vec3b>(y, x);
            const double b = p[0] / 255.0, g = p[1] / 255.0, r = p[2] / 255.0;
            const double luma = kr * r + kg * g + kb * b;
            s.bytes[0][static_cast<size_t>(y * y_stride + x)] = quant(luma, false);
            const size_t c = static_cast<size_t>((y / 2) * cw + x / 2);
            cb_sum[c] += (b - luma) / (2 * (1 - kb));
            cr_sum[c] += (r - luma) / (2 * (1 - kr));
            n[c] += 1;
        }
    }
    fr.planes[0] = {s.bytes[0].data(), s.bytes[0].size(), y_stride, 1};
    if (format == "i420") {
        const int c_stride = cw + pad;
        s.bytes[1].assign(static_cast<size_t>(c_stride * ch), 0);
        s.bytes[2].assign(s.bytes[1].size(), 0);
        for (int y = 0; y < ch; ++y) {
            for (int x = 0; x < cw; ++x) {
                const size_t c = static_cast<size_t>(y * cw + x);
                s.bytes[1][static_cast<size_t>(y * c_stride + x)] = quant(cb_sum[c] / n[c], true);
                s.bytes[2][static_cast<size_t>(y * c_stride + x)] = quant(cr_sum[c] / n[c], true);
            }
        }
        fr.planes[1] = {s.bytes[1].data(), s.bytes[1].size(), c_stride, 1};
        fr.planes[2] = {s.bytes[2].data(), s.bytes[2].size(), c_stride, 1};
        return s;
    }
    // NV12 (U first) or NV21 (V first), interleaved.
    const bool nv21 = format == "nv21";
    const int c_stride = cw * 2 + pad;
    s.bytes[1].assign(static_cast<size_t>(c_stride * ch), 0);
    for (int y = 0; y < ch; ++y) {
        for (int x = 0; x < cw; ++x) {
            const size_t c = static_cast<size_t>(y * cw + x);
            uint8_t *q = &s.bytes[1][static_cast<size_t>(y * c_stride + 2 * x)];
            q[nv21 ? 1 : 0] = quant(cb_sum[c] / n[c], true);
            q[nv21 ? 0 : 1] = quant(cr_sum[c] / n[c], true);
        }
    }
    const uint8_t *base = s.bytes[1].data();
    const size_t len = s.bytes[1].size();
    fr.planes[1] = {nv21 ? base + 1 : base, nv21 ? len - 1 : len, c_stride, 2};
    fr.planes[2] = {nv21 ? base : base + 1, nv21 ? len : len - 1, c_stride, 2};
    return s;
}

int expected_flags(const std::string &text) {
    static const std::map<std::string, int> names = {
        {"no_grid", RUBIK_FRAME_NO_GRID}, {"low_light", RUBIK_FRAME_LOW_LIGHT}, {"glare", RUBIK_FRAME_GLARE},
        {"blur", RUBIK_FRAME_BLUR},       {"clipped", RUBIK_FRAME_CLIPPED},     {"too_small", RUBIK_FRAME_TOO_SMALL},
        {"skewed", RUBIK_FRAME_SKEWED}};
    int flags = 0;
    std::stringstream in(text);
    std::string name;
    while (std::getline(in, name, ',')) {
        if (name != "none") flags |= names.at(name);
    }
    return flags;
}

std::string flag_names(int flags) {
    const char *names[] = {"no_grid", "low_light", "glare", "blur", "clipped", "too_small", "skewed"};
    std::string out;
    for (int k = 0; k < 7; ++k) {
        if (flags & (1 << k)) out += std::string(out.empty() ? "" : ",") + names[k];
    }
    return out.empty() ? "none" : out;
}

cv::Vec3f to_lab(cv::Vec3f bgr) {
    cv::Mat in(1, 1, CV_32FC3, cv::Scalar(bgr[0], bgr[1], bgr[2])), out;
    cv::cvtColor(in, out, cv::COLOR_BGR2Lab);
    return out.at<cv::Vec3f>(0, 0);
}

// The face letters in image order: row-major from the image's top-left after the in-plane
// rotation, turned by the nearest quarter turn.
std::string image_order(const std::string &face, double angle) {
    int turns = static_cast<int>(std::lround(angle / 90.0)) % 4;
    if (turns < 0) turns += 4;
    std::string grid = face;
    for (int t = 0; t < turns; ++t) {
        std::string next = grid;
        for (int r = 0; r < 3; ++r) {
            for (int c = 0; c < 3; ++c) next[static_cast<size_t>(r * 3 + c)] = grid[static_cast<size_t>((2 - c) * 3 + r)];
        }
        grid = next;
    }
    return grid;
}

}  // namespace

TEST_CASE("frame analysis: every fixture in spec/fixtures/frames.txt") {
    const std::vector<Fixture> fixtures = load_fixtures();
    CHECK(fixtures.size() >= 30);
    for (const auto &f : fixtures) {
        const Scene scene = render(f);
        StoredFrame stored = store(f, scene.bgr);
        rubik_frame_analysis result;
        if (rubik_analyze_frame(&stored.frame, &result) != RUBIK_STATUS_OK) {
            CHECK_EQ(f.label, std::string("returned OK"));
            continue;
        }
        const int expected = expected_flags(f.get("expect", "none"));
        if (std::getenv("RUBIK_FRAME_DEBUG")) {  // the numbers behind the thresholds
            std::cerr << "  " << f.label << ": " << flag_names(result.quality) << " sharpness " << result.sharpness
                      << " brightness " << result.brightness << " glare " << result.glare << "\n";
        }
        if (result.quality != expected) {
            std::cerr << "  " << f.label << ": flags " << flag_names(result.quality) << ", expected "
                      << flag_names(expected) << " (sharpness " << result.sharpness << ", brightness "
                      << result.brightness << ", glare " << result.glare << ")\n";
            CHECK_EQ(flag_names(result.quality), flag_names(expected));
        }
        if (expected & RUBIK_FRAME_NO_GRID) {
            CHECK_EQ(result.grid_found, 0);
            continue;
        }
        if (!result.grid_found) {
            CHECK_EQ(f.label, std::string("grid found"));
            continue;
        }
        // Corners: the truth corners in image order are the rendered ones turned like the cells.
        const int width = scene.bgr.cols, height = scene.bgr.rows;
        int turns = static_cast<int>(std::lround(f.number("angle", 0) / 90.0)) % 4;
        if (turns < 0) turns += 4;
        for (size_t k = 0; k < 4; ++k) {
            const cv::Point2d truth = scene.corners[(k + 4 - static_cast<size_t>(turns)) % 4];
            const double dx = result.corners[k][0] - truth.x / width, dy = result.corners[k][1] - truth.y / height;
            // A corner outside the guide (a clipped face) is extrapolated from the stickers
            // inside it, so it gets a looser bound.
            const cv::Rect2d guide = guide_rect(f, width, height);
            const bool outside = truth.x < guide.x || truth.y < guide.y || truth.x > guide.x + guide.width ||
                                 truth.y > guide.y + guide.height;
            const double tolerance = outside ? 0.05 : 0.02;
            if (std::hypot(dx, dy) > tolerance) {
                std::cerr << "  " << f.label << ": corner " << k << " off by " << std::hypot(dx, dy) << "\n";
                CHECK(std::hypot(dx, dy) <= tolerance);
            }
        }
        // Colours: each sample is nearest to its own sticker colour (glare-hit cells aside).
        const std::string order = image_order(scene.face, f.number("angle", 0));
        const double light = f.number("light", 1.0);
        for (size_t cell = 0; cell < 9; ++cell) {
            if (result.cells[cell].glare > 0.2f) continue;
            const cv::Vec3f lab(result.cells[cell].lab[0], result.cells[cell].lab[1], result.cells[cell].lab[2]);
            char nearest = '?';
            double best = 1e9;
            for (const char c : std::string("WYROBG")) {
                const double d = cv::norm(lab - to_lab(palette(c) * static_cast<float>(light)));
                if (d < best) {
                    best = d;
                    nearest = c;
                }
            }
            if (nearest != order[cell]) {
                std::cerr << "  " << f.label << ": cell " << cell << " reads " << nearest << ", is " << order[cell]
                          << "\n";
                CHECK_EQ(nearest, order[cell]);
            }
        }
    }
}

// Calibration (S3-05) sets thresholds from FrameMeasures alone, so each flag must be exactly
// its measure against its threshold, and other thresholds must flip the flags accordingly.
TEST_CASE("frame analysis: each quality flag is its measure against its threshold") {
    using rubik::vision::FrameMeasures;
    using rubik::vision::FrameThresholds;
    const auto flags_from = [](const FrameMeasures &m, const FrameThresholds &t, bool grid) {
        int q = grid ? 0 : RUBIK_FRAME_NO_GRID;
        if (m.brightness < t.low_light) q |= RUBIK_FRAME_LOW_LIGHT;
        if (m.sharpness < t.blur) q |= RUBIK_FRAME_BLUR;
        if (!grid) return q;
        if (m.max_cell_glare > t.cell_glare) q |= RUBIK_FRAME_GLARE;
        if (m.corner_margin < t.clipped_margin) q |= RUBIK_FRAME_CLIPPED;
        if (m.aspect < t.skew_aspect || m.max_angle_error > t.skew_angle_deg) q |= RUBIK_FRAME_SKEWED;
        if (m.size < t.too_small) q |= RUBIK_FRAME_TOO_SMALL;
        return q;
    };
    FrameThresholds strict;  // every limit moved so that the fixtures flip
    strict.low_light = 0.5f;
    strict.blur = 0.2f;
    strict.cell_glare = 0.01f;
    strict.clipped_margin = 0.2f;
    strict.too_small = 0.9f;
    strict.skew_aspect = 0.95f;
    strict.skew_angle_deg = 3.0f;
    int checked = 0;
    for (const auto &f : load_fixtures()) {
        const Scene scene = render(f);
        StoredFrame stored = store(f, scene.bgr);
        for (const FrameThresholds &limits : {rubik::vision::frame_thresholds(), strict}) {
            rubik_frame_analysis result;
            FrameMeasures m;
            rubik::vision::analyze_frame(stored.frame, result, limits, &m);
            const int expected = flags_from(m, limits, result.grid_found != 0);
            if (result.quality != expected) {
                std::cerr << "  " << f.label << ": flags " << flag_names(result.quality) << ", measures give "
                          << flag_names(expected) << "\n";
                CHECK_EQ(flag_names(result.quality), flag_names(expected));
            }
            CHECK(m.brightness == result.brightness && m.sharpness == result.sharpness);
            ++checked;
        }
    }
    CHECK(checked >= 60);
}

// spec/scan/frame-thresholds.json is the record of where the thresholds came from
// (scripts/calibrate_scan.py writes it and the defaults in frame_analysis.h together).
TEST_CASE("frame analysis: thresholds match spec/scan/frame-thresholds.json") {
    std::ifstream in(std::string(RUBIK_SPEC_DIR) + "/scan/frame-thresholds.json");
    CHECK(in.good());
    std::stringstream text;
    text << in.rdbuf();
    const std::string json = text.str();
    const auto value = [&](const std::string &key) {
        const size_t at = json.find("\"" + key + "\":");
        CHECK(at != std::string::npos);
        return at == std::string::npos ? -1.0 : std::strtod(json.c_str() + at + key.size() + 3, nullptr);
    };
    const rubik::vision::FrameThresholds &t = rubik::vision::frame_thresholds();
    const std::pair<const char *, float> fields[] = {
        {"low_light", t.low_light},     {"blur", t.blur},           {"cell_glare", t.cell_glare},
        {"clipped_margin", t.clipped_margin}, {"too_small", t.too_small}, {"skew_aspect", t.skew_aspect},
        {"skew_angle_deg", t.skew_angle_deg},
    };
    for (const auto &[key, code] : fields) {
        const double recorded = value(key);
        if (std::abs(recorded - static_cast<double>(code)) > 1e-6) {
            std::cerr << "  " << key << ": frame_analysis.h has " << code << ", the JSON " << recorded << "\n";
            CHECK(std::abs(recorded - static_cast<double>(code)) <= 1e-6);
        }
    }
}

// A recording stores the frame cropped to the guide (S3-05); replaying the crop must give
// exactly what the live analysis of the whole frame with that guide gave. The guide is given
// as float fractions that miss whole pixels (0.45f * 1920 = 863.99998).
TEST_CASE("frame analysis: a frame cropped to the guide analyses exactly like the guided frame") {
    int checked = 0;
    for (const auto &f : load_fixtures()) {
        if (f.get("rotation", "0") != "0" || f.get("mirror", "0") == "1" || f.get("roi", "").size()) continue;
        const Scene scene = render(f);
        cv::Mat face;
        scene.bgr.convertTo(face, CV_8UC3, 255.0);
        // The whole frame: the scene placed where a 0.1/0.275/0.8/0.45 guide of a 1080x1920
        // frame falls (x 108, y 528, 864 x 864), resized to fill it.
        cv::Mat whole(1920, 1080, CV_8UC3, cv::Scalar(70, 80, 90));
        cv::Mat region = whole(cv::Rect(108, 528, 864, 864));
        cv::resize(face, region, region.size(), 0, 0, cv::INTER_AREA);
        const cv::Mat crop = region.clone();
        const auto analyse = [](const cv::Mat &bgr, bool guided) {
            cv::Mat bgra;
            cv::cvtColor(bgr, bgra, cv::COLOR_BGR2BGRA);
            rubik_frame frame{};
            frame.format = RUBIK_PIXEL_FORMAT_BGRA8;
            frame.width = bgra.cols;
            frame.height = bgra.rows;
            frame.planes[0] = {bgra.data, bgra.total() * 4, static_cast<int32_t>(bgra.step[0]), 4};
            if (guided) {
                frame.roi_x = 0.1f;
                frame.roi_y = 0.5f - 0.45f / 2;
                frame.roi_width = 0.8f;
                frame.roi_height = 0.45f;
            }
            rubik_frame_analysis out;
            rubik::vision::FrameMeasures m;
            rubik::vision::analyze_frame(frame, out, rubik::vision::frame_thresholds(), &m);
            return std::make_pair(out, m);
        };
        const auto [live, live_m] = analyse(whole, true);
        const auto [replay, replay_m] = analyse(crop, false);
        CHECK_EQ(live.quality, replay.quality);
        CHECK(live_m.brightness == replay_m.brightness && live_m.sharpness == replay_m.sharpness &&
              live_m.max_cell_glare == replay_m.max_cell_glare && live_m.size == replay_m.size &&
              live_m.aspect == replay_m.aspect && live_m.corner_margin == replay_m.corner_margin);
        for (int k = 0; k < RUBIK_GRID_CELLS; ++k) {
            CHECK(live.cells[k].lab[0] == replay.cells[k].lab[0] && live.cells[k].lab[1] == replay.cells[k].lab[1] &&
                  live.cells[k].lab[2] == replay.cells[k].lab[2]);
        }
        ++checked;
    }
    CHECK(checked >= 10);
}

TEST_CASE("frame analysis: rejects arguments out of range") {
    std::vector<uint8_t> pixels(64 * 48 * 4, 128);
    rubik_frame frame{};
    frame.format = RUBIK_PIXEL_FORMAT_BGRA8;
    frame.width = 64;
    frame.height = 48;
    frame.planes[0] = {pixels.data(), pixels.size(), 64 * 4, 4};
    rubik_frame_analysis out;
    CHECK_EQ(rubik_analyze_frame(&frame, &out), RUBIK_STATUS_OK);
    CHECK_EQ(out.grid_found, 0);
    CHECK(out.quality & RUBIK_FRAME_NO_GRID);
    CHECK_EQ(rubik_analyze_frame(nullptr, &out), RUBIK_STATUS_INVALID_ARGUMENT);
    CHECK_EQ(rubik_analyze_frame(&frame, nullptr), RUBIK_STATUS_INVALID_ARGUMENT);

    const auto rejected = [&](auto change) {
        rubik_frame bad = frame;
        change(bad);
        return rubik_analyze_frame(&bad, &out) == RUBIK_STATUS_INVALID_ARGUMENT;
    };
    CHECK(rejected([](rubik_frame &f) { f.format = 99; }));
    CHECK(rejected([](rubik_frame &f) { f.width = 0; }));
    CHECK(rejected([](rubik_frame &f) { f.height = 9000; }));
    CHECK(rejected([](rubik_frame &f) { f.rotation = 45; }));
    CHECK(rejected([](rubik_frame &f) { f.planes[0].data = nullptr; }));
    CHECK(rejected([](rubik_frame &f) { f.planes[0].row_stride = 63 * 4; }));     // shorter than a row
    CHECK(rejected([](rubik_frame &f) { f.planes[0].pixel_stride = 3; }));
    CHECK(rejected([](rubik_frame &f) { f.planes[0].length -= 1; }));           // one byte short
    CHECK(rejected([](rubik_frame &f) { f.roi_x = 0.5f, f.roi_width = 0.6f, f.roi_height = 0.5f; }));
    CHECK(rejected([](rubik_frame &f) { f.roi_y = -0.1f; }));
    CHECK(rejected([](rubik_frame &f) { f.roi_width = std::nanf(""); }));
    CHECK(rejected([](rubik_frame &f) {
        f.format = RUBIK_PIXEL_FORMAT_YUV420;  // chroma planes missing
    }));
    CHECK(rejected([](rubik_frame &f) {
        f.format = RUBIK_PIXEL_FORMAT_YUV420;
        f.planes[1] = f.planes[2] = f.planes[0];
        f.range = 7;
    }));
}
