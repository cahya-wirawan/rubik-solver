// Frame analysis (S3-02, TDD §7.1 step 2). Project code.
//
// 1. Read the guide region of the frame into a small upright, unmirrored float BGR image
//    (any supported layout, stride, rotation, mirror), averaging blocks to about kWorkSide px.
// 2. Find sticker-like quadrilaterals: regions enclosed by colour edges (Canny on each
//    channel, so stickers touching without a dark gap still separate), at full and at half
//    size. The half-size pass is median-filtered, so textured stickers (glitter) that break
//    into fragments at full size still come out whole.
// 3. Put the stickers on a lattice: from each seed sticker's edge directions, the pitch that
//    puts the most sticker centres on lattice points, so stickers two cells apart (a missing
//    neighbour between them) and stickers found at different sizes still line up. Keep the
//    best 3x3 window with at least five stickers spanning all rows and columns.
// 4. Fit a homography from the lattice to the sticker centres (least squares), orient it so
//    the grid reads row-major from the image's top-left, and rectify the grid.
// 5. Sample each cell's interior (the centre on a ring, around any logo) in CIELAB, dropping
//    glare pixels and outliers, and set the quality flags.
#include "frame_analysis.h"

#include <opencv2/core.hpp>
#include <opencv2/imgproc.hpp>

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <limits>
#include <vector>

namespace rubik::vision {

namespace {

constexpr int kWorkSide = 360;  // longest side of the working image, px
constexpr int kCell = 64;       // rectified cell size, px
constexpr int kMaxSide = 8192;
constexpr double kSecondScale = 0.5;  // the second sticker pass works at this size
constexpr int kSecondScaleMedian = 3; // median filter before that pass's edges, px
constexpr double kMinStickerSide = 1.0 / 28;  // smallest sticker side, fraction of the image's shorter side
constexpr double kPi = 3.14159265358979323846;

// ---- 1. Reading the frame ---------------------------------------------------------------

struct Rgb {
    float r, g, b;
};

// Pixel access in stored (sensor) coordinates for every supported layout.
class PixelReader {
public:
    explicit PixelReader(const rubik_frame &frame) : frame_(frame) {
        if (frame.format == RUBIK_PIXEL_FORMAT_YUV420) {
            const bool bt709 = frame.matrix == RUBIK_YUV_MATRIX_BT709;
            kr_ = bt709 ? 0.2126f : 0.299f;
            kb_ = bt709 ? 0.0722f : 0.114f;
            kg_ = 1.0f - kr_ - kb_;
            const bool full = frame.range == RUBIK_YUV_RANGE_FULL;
            y_offset_ = full ? 0.0f : 16.0f;
            y_scale_ = full ? 1.0f / 255.0f : 1.0f / 219.0f;
            c_scale_ = full ? 1.0f / 255.0f : 1.0f / 224.0f;
        }
    }

    Rgb at(int x, int y) const {
        const rubik_plane *planes = frame_.planes;
        if (frame_.format != RUBIK_PIXEL_FORMAT_YUV420) {
            const uint8_t *p = planes[0].data + static_cast<size_t>(y) * static_cast<size_t>(planes[0].row_stride) +
                               static_cast<size_t>(x) * static_cast<size_t>(planes[0].pixel_stride);
            const float a = p[0] / 255.0f, g = p[1] / 255.0f, c = p[2] / 255.0f;
            return frame_.format == RUBIK_PIXEL_FORMAT_BGRA8 ? Rgb{c, g, a} : Rgb{a, g, c};
        }
        const auto sample = [&](int plane, int px, int py) {
            return planes[plane].data[static_cast<size_t>(py) * static_cast<size_t>(planes[plane].row_stride) +
                                      static_cast<size_t>(px) * static_cast<size_t>(planes[plane].pixel_stride)];
        };
        const float luma = (static_cast<float>(sample(0, x, y)) - y_offset_) * y_scale_;
        const float cb = (static_cast<float>(sample(1, x / 2, y / 2)) - 128.0f) * c_scale_;
        const float cr = (static_cast<float>(sample(2, x / 2, y / 2)) - 128.0f) * c_scale_;
        const float r = luma + 2.0f * (1.0f - kr_) * cr;
        const float b = luma + 2.0f * (1.0f - kb_) * cb;
        const float g = (luma - kr_ * r - kb_ * b) / kg_;
        return {std::clamp(r, 0.0f, 1.0f), std::clamp(g, 0.0f, 1.0f), std::clamp(b, 0.0f, 1.0f)};
    }

private:
    const rubik_frame &frame_;
    float kr_ = 0, kb_ = 0, kg_ = 1, y_offset_ = 0, y_scale_ = 1, c_scale_ = 1;
};

struct Working {
    cv::Mat bgr;          // CV_32FC3, 0-1, upright and unmirrored
    double roi_x = 0;     // guide region in upright pixels
    double roi_y = 0;
    double scale = 1;     // upright pixels per working pixel
    int upright_width = 0;
    int upright_height = 0;
};

Working read_working(const rubik_frame &frame) {
    Working w;
    const bool sideways = frame.rotation == 90 || frame.rotation == 270;
    w.upright_width = sideways ? frame.height : frame.width;
    w.upright_height = sideways ? frame.width : frame.height;
    double rx = 0, ry = 0, rw = w.upright_width, rh = w.upright_height;
    if (frame.roi_width > 0 && frame.roi_height > 0) {
        // Whole pixels: the guide's fractions are floats (0.45f * 1920 = 863.99998), and a
        // sub-pixel difference in the region changes the working image enough to flip flags on
        // real frames. Rounded, a recording cropped to the guide (S3-05) replays exactly as the
        // live frame was analysed.
        const auto edge = [](float fraction, int side) {
            return std::round(static_cast<double>(fraction) * static_cast<double>(side));
        };
        rx = edge(frame.roi_x, w.upright_width);
        ry = edge(frame.roi_y, w.upright_height);
        rw = std::max(1.0, std::min(edge(frame.roi_x + frame.roi_width, w.upright_width),
                                    static_cast<double>(w.upright_width)) - rx);
        rh = std::max(1.0, std::min(edge(frame.roi_y + frame.roi_height, w.upright_height),
                                    static_cast<double>(w.upright_height)) - ry);
    }
    w.roi_x = rx;
    w.roi_y = ry;
    w.scale = std::max(1.0, std::max(rw, rh) / kWorkSide);
    const int out_w = std::max(1, static_cast<int>(rw / w.scale));
    const int out_h = std::max(1, static_cast<int>(rh / w.scale));
    const int samples = std::clamp(static_cast<int>(std::ceil(w.scale)), 1, 3);

    const PixelReader reader(frame);
    const int sw = frame.width, sh = frame.height, uw = w.upright_width;
    // Upright (u, v) -> stored (x, y): undo the mirror, then the clockwise rotation.
    const auto stored = [&](int u, int v, int &x, int &y) {
        if (frame.mirrored) u = uw - 1 - u;
        switch (frame.rotation) {
            case 90: x = v; y = sh - 1 - u; break;
            case 180: x = sw - 1 - u; y = sh - 1 - v; break;
            case 270: x = sw - 1 - v; y = u; break;
            default: x = u; y = v; break;
        }
    };
    w.bgr.create(out_h, out_w, CV_32FC3);
    const int origin_u = static_cast<int>(rx), origin_v = static_cast<int>(ry);
    const float weight = 1.0f / static_cast<float>(samples * samples);
    for (int j = 0; j < out_h; ++j) {
        auto *row = w.bgr.ptr<cv::Vec3f>(j);
        for (int i = 0; i < out_w; ++i) {
            float r = 0, g = 0, b = 0;
            for (int sy = 0; sy < samples; ++sy) {
                for (int sx = 0; sx < samples; ++sx) {
                    // Offsets within the region, truncated before adding its (whole-pixel)
                    // origin, so a frame cropped to the region samples the same pixels.
                    const int du = static_cast<int>((i + (sx + 0.5) / samples) * w.scale);
                    const int dv = static_cast<int>((j + (sy + 0.5) / samples) * w.scale);
                    const int u = std::clamp(origin_u + du, 0, w.upright_width - 1);
                    const int v = std::clamp(origin_v + dv, 0, w.upright_height - 1);
                    int x = 0, y = 0;
                    stored(u, v, x, y);
                    const Rgb c = reader.at(x, y);
                    r += c.r;
                    g += c.g;
                    b += c.b;
                }
            }
            row[i] = cv::Vec3f(b * weight, g * weight, r * weight);
        }
    }
    return w;
}

float mean_luma(const cv::Mat &bgr) {
    const cv::Scalar m = cv::mean(bgr);
    return static_cast<float>(0.114 * m[0] + 0.587 * m[1] + 0.299 * m[2]);
}

// Edge energy relative to contrast: variance of the Laplacian over variance of the grey
// image. Independent of exposure; drops as edges soften.
float sharpness(const cv::Mat &bgr) {
    cv::Mat grey, laplacian;
    cv::cvtColor(bgr, grey, cv::COLOR_BGR2GRAY);
    cv::Laplacian(grey, laplacian, CV_32F);
    cv::Scalar mean, lap_dev, grey_dev;
    cv::meanStdDev(laplacian, mean, lap_dev);
    cv::meanStdDev(grey, mean, grey_dev);
    const double contrast = grey_dev[0] * grey_dev[0];
    return contrast < 1e-6 ? 0.0f : static_cast<float>(lap_dev[0] * lap_dev[0] / contrast);
}

// ---- 2. Sticker candidates --------------------------------------------------------------

struct Sticker {
    std::array<cv::Point2d, 4> corners;  // convex, in order around the sticker
    cv::Point2d centre;
    double area = 0;
    cv::Point2d edge_a, edge_b;  // mean vectors of the two pairs of opposite edges
};

double angle_deg(cv::Point2d a, cv::Point2d b) {
    const double c = a.dot(b) / (std::hypot(a.x, a.y) * std::hypot(b.x, b.y) + 1e-12);
    return std::acos(std::clamp(c, -1.0, 1.0)) * 180.0 / kPi;
}

// Sticker candidates in `bgr`, in its own pixels. median > 0: median-filter it first.
std::vector<Sticker> stickers_at(const cv::Mat &bgr, int median) {
    cv::Mat bgr8;
    bgr.convertTo(bgr8, CV_8UC3, 255.0);
    if (median > 0) cv::medianBlur(bgr8, bgr8, median);
    cv::GaussianBlur(bgr8, bgr8, cv::Size(3, 3), 0);
    std::vector<cv::Mat> channels;
    cv::split(bgr8, channels);
    cv::Mat edges = cv::Mat::zeros(bgr8.size(), CV_8U);
    for (const auto &channel : channels) {
        cv::Mat e;
        cv::Canny(channel, e, 25, 70);
        cv::bitwise_or(edges, e, edges);
    }
    cv::dilate(edges, edges, cv::Mat(), cv::Point(-1, -1), 1);
    cv::Mat regions;
    cv::bitwise_not(edges, regions);

    std::vector<std::vector<cv::Point>> contours;
    cv::findContours(regions, contours, cv::RETR_LIST, cv::CHAIN_APPROX_SIMPLE);
    const double side = std::min(bgr.cols, bgr.rows);
    const double min_area = (side * kMinStickerSide) * (side * kMinStickerSide), max_area = (side / 2.4) * (side / 2.4);
    std::vector<Sticker> stickers;
    for (const auto &contour : contours) {
        const double area = cv::contourArea(contour);
        if (area < min_area || area > max_area) continue;
        std::vector<cv::Point> hull;
        cv::convexHull(contour, hull);
        const double hull_area = cv::contourArea(hull);
        if (hull_area <= 0 || area / hull_area < 0.88) continue;
        std::vector<cv::Point> poly;
        for (const double eps : {0.04, 0.06, 0.08}) {
            cv::approxPolyDP(hull, poly, eps * cv::arcLength(hull, true), true);
            if (poly.size() <= 4) break;
        }
        if (poly.size() != 4 || !cv::isContourConvex(poly) || cv::contourArea(poly) / hull_area < 0.85) continue;
        Sticker s;
        for (size_t k = 0; k < 4; ++k) s.corners[k] = cv::Point2d(poly[k].x, poly[k].y);
        double shortest = std::numeric_limits<double>::max(), longest = 0;
        bool square_enough = true;
        for (size_t k = 0; k < 4; ++k) {
            const cv::Point2d prev = s.corners[(k + 3) % 4], here = s.corners[k], next = s.corners[(k + 1) % 4];
            const double len = std::hypot(next.x - here.x, next.y - here.y);
            shortest = std::min(shortest, len);
            longest = std::max(longest, len);
            const double angle = angle_deg(prev - here, next - here);
            if (angle < 45 || angle > 135) square_enough = false;
        }
        if (!square_enough || shortest / longest < 0.3) continue;
        s.centre = (s.corners[0] + s.corners[1] + s.corners[2] + s.corners[3]) * 0.25;
        s.area = area;
        s.edge_a = ((s.corners[1] - s.corners[0]) + (s.corners[2] - s.corners[3])) * 0.5;
        s.edge_b = ((s.corners[3] - s.corners[0]) + (s.corners[2] - s.corners[1])) * 0.5;
        stickers.push_back(s);
    }
    return stickers;
}

std::vector<Sticker> find_stickers(const cv::Mat &bgr) {
    std::vector<Sticker> stickers = stickers_at(bgr, 0);
    cv::Mat small;
    cv::resize(bgr, small, cv::Size(), kSecondScale, kSecondScale, cv::INTER_AREA);
    const double k = static_cast<double>(bgr.cols) / small.cols;
    for (Sticker s : stickers_at(small, kSecondScaleMedian)) {
        for (auto &c : s.corners) c *= k;
        s.centre *= k;
        s.area *= k * k;
        s.edge_a *= k;
        s.edge_b *= k;
        stickers.push_back(s);
    }
    // The same sticker can pass twice (once per size, or its region and a slightly smaller
    // nested one); keep the larger. Candidates of another size at the same place (an outline
    // around the whole face, a logo) stay: the lattice skips sizes far from the seed's.
    std::sort(stickers.begin(), stickers.end(), [](const Sticker &a, const Sticker &b) { return a.area > b.area; });
    std::vector<Sticker> unique;
    for (const auto &s : stickers) {
        const bool taken = std::any_of(unique.begin(), unique.end(), [&](const Sticker &u) {
            return u.area < 1.5 * s.area &&
                   std::hypot(u.centre.x - s.centre.x, u.centre.y - s.centre.y) < 0.2 * std::sqrt(u.area);
        });
        if (!taken) unique.push_back(s);
    }
    return unique;
}

// ---- 3. Lattice -------------------------------------------------------------------------

struct LatticeMember {
    size_t sticker;
    int i, j;  // lattice coordinates along the seed's two edge directions
};

cv::Point2d unit(cv::Point2d v) { return v / (std::hypot(v.x, v.y) + 1e-12); }

// Lattice coordinates from the seed: each candidate's offset from the seed sticker along the
// seed's two edge directions, divided by the pitch (centre spacing in edge lengths) that puts
// the most candidates within kLatticeTolerance of a lattice point no more than two cells away.
// A ratio, so sticker size and gap width don't matter; one affine frame for the whole face,
// which holds over the three cells for the tilts the scan accepts.
constexpr double kLatticeTolerance = 0.22;  // cells

std::vector<LatticeMember> lattice_from(const std::vector<Sticker> &stickers, size_t seed) {
    cv::Point2d a = stickers[seed].edge_a, b = stickers[seed].edge_b;
    // Right-handed in image coordinates (y down), so the lattice is never a mirror image.
    if (a.x * b.y - a.y * b.x < 0) b = -b;
    const double det = a.x * b.y - a.y * b.x;
    std::vector<LatticeMember> best;
    if (std::abs(det) < 1e-9) return best;
    double best_error = 0;
    for (int step = 0; step <= 55; ++step) {  // pitch 0.9 to 2.0 edge lengths
        const double pitch = 0.9 + 0.02 * step;
        std::vector<LatticeMember> members{{seed, 0, 0}};
        double error = 0;
        for (size_t k = 0; k < stickers.size(); ++k) {
            if (k == seed || stickers[k].area < 0.25 * stickers[seed].area || stickers[k].area > 4 * stickers[seed].area)
                continue;
            const cv::Point2d d = stickers[k].centre - stickers[seed].centre;
            const double ra = (d.x * b.y - d.y * b.x) / det / pitch, rb = (a.x * d.y - a.y * d.x) / det / pitch;
            const double na = std::round(ra), nb = std::round(rb);
            if (std::abs(na) > 2 || std::abs(nb) > 2) continue;
            const double e = std::hypot(ra - na, rb - nb);
            if (e > kLatticeTolerance) continue;
            const int i = static_cast<int>(na), j = static_cast<int>(nb);
            // One sticker per lattice point; candidates come largest first.
            if (std::any_of(members.begin(), members.end(), [&](const LatticeMember &m) { return m.i == i && m.j == j; }))
                continue;
            members.push_back({k, i, j});
            error += e;
        }
        if (members.size() > best.size() || (members.size() == best.size() && error < best_error)) {
            best = members;
            best_error = error;
        }
    }
    return best;
}

// Least-squares homography (normalized DLT) mapping src to dst, at least four points.
bool fit_homography(const std::vector<cv::Point2d> &src, const std::vector<cv::Point2d> &dst, cv::Matx33d &h) {
    const auto normalizer = [](const std::vector<cv::Point2d> &pts) {
        cv::Point2d c(0, 0);
        for (const auto &p : pts) c += p;
        c /= static_cast<double>(pts.size());
        double d = 0;
        for (const auto &p : pts) d += std::hypot(p.x - c.x, p.y - c.y);
        d /= static_cast<double>(pts.size());
        const double s = d > 1e-12 ? std::sqrt(2.0) / d : 1.0;
        return cv::Matx33d(s, 0, -s * c.x, 0, s, -s * c.y, 0, 0, 1);
    };
    const cv::Matx33d ts = normalizer(src), td = normalizer(dst);
    cv::Mat a(static_cast<int>(2 * src.size()), 9, CV_64F, cv::Scalar(0));
    for (size_t k = 0; k < src.size(); ++k) {
        const cv::Vec3d p = ts * cv::Vec3d(src[k].x, src[k].y, 1), q = td * cv::Vec3d(dst[k].x, dst[k].y, 1);
        const double x = p[0] / p[2], y = p[1] / p[2], u = q[0] / q[2], v = q[1] / q[2];
        double *r0 = a.ptr<double>(static_cast<int>(2 * k)), *r1 = a.ptr<double>(static_cast<int>(2 * k + 1));
        const double row0[9] = {-x, -y, -1, 0, 0, 0, u * x, u * y, u};
        const double row1[9] = {0, 0, 0, -x, -y, -1, v * x, v * y, v};
        std::copy(row0, row0 + 9, r0);
        std::copy(row1, row1 + 9, r1);
    }
    cv::Mat w, u, vt;
    cv::SVD::compute(a, w, u, vt, cv::SVD::FULL_UV);
    const cv::Mat last = vt.row(8);
    const cv::Matx33d hn(last.at<double>(0), last.at<double>(1), last.at<double>(2), last.at<double>(3),
                         last.at<double>(4), last.at<double>(5), last.at<double>(6), last.at<double>(7),
                         last.at<double>(8));
    h = td.inv() * hn * ts;
    if (std::abs(h(2, 2)) < 1e-12) return false;
    h = h * (1.0 / h(2, 2));
    return true;
}

cv::Point2d apply(const cv::Matx33d &h, cv::Point2d p) {
    const cv::Vec3d q = h * cv::Vec3d(p.x, p.y, 1);
    return {q[0] / q[2], q[1] / q[2]};
}

// Fits the window's lattice points to their sticker centres, dropping the worst point while
// the mean error exceeds 0.15 cells (a merged or misplaced candidate). Needs five points
// that still reach all three rows and columns.
bool fit_window(std::vector<cv::Point2d> &src, std::vector<cv::Point2d> &dst, cv::Matx33d &h, double &error) {
    while (src.size() >= 5) {
        bool cols[3] = {false, false, false}, rows[3] = {false, false, false};
        for (const auto &p : src) {
            cols[static_cast<int>(p.x * 3)] = true;
            rows[static_cast<int>(p.y * 3)] = true;
        }
        if (!(cols[0] && cols[2] && rows[0] && rows[2]) || !fit_homography(src, dst, h)) return false;
        const cv::Point2d step = apply(h, {0.5, 0.5}) - apply(h, {1.0 / 6, 0.5});
        const double cell = std::hypot(step.x, step.y) + 1e-9;
        size_t worst = 0;
        double worst_error = -1;
        error = 0;
        for (size_t k = 0; k < src.size(); ++k) {
            const cv::Point2d p = apply(h, src[k]);
            const double e = std::hypot(p.x - dst[k].x, p.y - dst[k].y) / cell;
            error += e;
            if (e > worst_error) {
                worst_error = e;
                worst = k;
            }
        }
        error /= static_cast<double>(src.size());
        if (error <= 0.15) return true;
        src.erase(src.begin() + static_cast<std::ptrdiff_t>(worst));
        dst.erase(dst.begin() + static_cast<std::ptrdiff_t>(worst));
    }
    return false;
}

struct Grid {
    cv::Matx33d unit_to_image;  // (s, t) in [0,1]^2, row-major from the image's top-left
    std::array<cv::Point2d, 4> corners;
};

// The best 3x3 grid among the stickers, if any.
bool find_grid(const std::vector<Sticker> &stickers, Grid &grid) {
    int best_count = 0;
    double best_error = std::numeric_limits<double>::max();
    for (size_t seed = 0; seed < stickers.size(); ++seed) {
        const std::vector<LatticeMember> members = lattice_from(stickers, seed);
        if (members.size() < 5) continue;
        int min_i = 0, min_j = 0, max_i = 0, max_j = 0;
        for (const auto &m : members) {
            min_i = std::min(min_i, m.i);
            min_j = std::min(min_j, m.j);
            max_i = std::max(max_i, m.i);
            max_j = std::max(max_j, m.j);
        }
        for (int i0 = min_i; i0 <= max_i - 2; ++i0) {
            for (int j0 = min_j; j0 <= max_j - 2; ++j0) {
                std::vector<cv::Point2d> src, dst;
                for (const auto &m : members) {
                    if (m.i < i0 || m.i > i0 + 2 || m.j < j0 || m.j > j0 + 2) continue;
                    src.emplace_back((m.i - i0 + 0.5) / 3.0, (m.j - j0 + 0.5) / 3.0);
                    dst.push_back(stickers[m.sticker].centre);
                }
                cv::Matx33d h;
                double error = 0;
                if (!fit_window(src, dst, h, error)) continue;
                const int count = static_cast<int>(src.size());
                if (count < best_count || (count == best_count && error >= best_error)) continue;
                best_count = count;
                best_error = error;
                grid.unit_to_image = h;
            }
        }
    }
    if (best_count == 0) return false;
    // Reorder: the lattice may run in any of four directions; start at the corner whose
    // edges point most nearly right and down in the image.
    const cv::Point2d lattice[4] = {{0, 0}, {1, 0}, {1, 1}, {0, 1}};
    std::array<cv::Point2d, 4> image;
    for (size_t k = 0; k < 4; ++k) image[k] = apply(grid.unit_to_image, lattice[k]);
    size_t start = 0;
    double best_score = -std::numeric_limits<double>::max();
    for (size_t r = 0; r < 4; ++r) {
        const cv::Point2d right = unit(image[(r + 1) % 4] - image[r]), down = unit(image[(r + 3) % 4] - image[r]);
        const double score = right.x + down.y;
        if (score > best_score) {
            best_score = score;
            start = r;
        }
    }
    const cv::Point2d o = lattice[start], s_axis = lattice[(start + 1) % 4] - o, t_axis = lattice[(start + 3) % 4] - o;
    const cv::Matx33d to_lattice(s_axis.x, t_axis.x, o.x, s_axis.y, t_axis.y, o.y, 0, 0, 1);
    grid.unit_to_image = grid.unit_to_image * to_lattice;
    for (size_t k = 0; k < 4; ++k) grid.corners[k] = image[(start + k) % 4];
    // Corners in image order must turn clockwise (y down); anything else is a bad fit.
    const cv::Point2d e1 = grid.corners[1] - grid.corners[0], e2 = grid.corners[3] - grid.corners[0];
    return e1.x * e2.y - e1.y * e2.x > 0;
}

// ---- 5. Sampling ------------------------------------------------------------------------

void sample_cell(const cv::Mat &rect_bgr, const cv::Mat &rect_lab, int row, int col, rubik_cell_sample &out,
                 int &glare_pixels, int &total_pixels) {
    std::vector<cv::Vec3f> lab, bgr;
    int glare = 0, total = 0;
    const bool centre = row == 1 && col == 1;
    for (int y = row * kCell; y < (row + 1) * kCell; ++y) {
        for (int x = col * kCell; x < (col + 1) * kCell; ++x) {
            const double fx = (x - col * kCell + 0.5) / kCell - 0.5, fy = (y - row * kCell + 0.5) / kCell - 0.5;
            if (centre) {
                const double r = std::hypot(fx, fy);
                if (r < 0.28 || r > 0.4) continue;  // a ring around a centre logo
            } else if (std::abs(fx) > 0.3 || std::abs(fy) > 0.3) {
                continue;
            }
            ++total;
            const cv::Vec3f c = rect_bgr.at<cv::Vec3f>(y, x);
            const float hi = std::max({c[0], c[1], c[2]}), lo = std::min({c[0], c[1], c[2]});
            if (hi >= 0.98f && lo >= 0.85f) {
                ++glare;
                continue;
            }
            lab.push_back(rect_lab.at<cv::Vec3f>(y, x));
            bgr.push_back(c);
        }
    }
    glare_pixels += glare;
    total_pixels += total;
    out.glare = total ? static_cast<float>(glare) / static_cast<float>(total) : 0.0f;
    if (lab.empty()) return;
    // Median per channel, then keep the pixels near it.
    cv::Vec3f median;
    for (int ch = 0; ch < 3; ++ch) {
        std::vector<float> v(lab.size());
        for (size_t k = 0; k < lab.size(); ++k) v[k] = lab[k][ch];
        std::nth_element(v.begin(), v.begin() + static_cast<std::ptrdiff_t>(v.size() / 2), v.end());
        median[ch] = v[v.size() / 2];
    }
    std::vector<float> distance(lab.size());
    for (size_t k = 0; k < lab.size(); ++k) distance[k] = static_cast<float>(cv::norm(lab[k] - median));
    std::vector<float> sorted = distance;
    std::nth_element(sorted.begin(), sorted.begin() + static_cast<std::ptrdiff_t>(sorted.size() / 2), sorted.end());
    const float limit = std::max(10.0f, 2.5f * sorted[sorted.size() / 2]);
    cv::Vec3d lab_sum(0, 0, 0), bgr_sum(0, 0, 0);
    int kept = 0;
    for (size_t k = 0; k < lab.size(); ++k) {
        if (distance[k] > limit) continue;
        lab_sum += cv::Vec3d(lab[k]);
        bgr_sum += cv::Vec3d(bgr[k]);
        ++kept;
    }
    const cv::Vec3d mean = lab_sum / kept, mean_bgr = bgr_sum / kept;
    double spread = 0;
    for (size_t k = 0; k < lab.size(); ++k) {
        if (distance[k] <= limit) spread += cv::norm(cv::Vec3d(lab[k]) - mean);
    }
    for (int ch = 0; ch < 3; ++ch) out.lab[ch] = static_cast<float>(mean[ch]);
    out.rgb[0] = static_cast<float>(mean_bgr[2]);
    out.rgb[1] = static_cast<float>(mean_bgr[1]);
    out.rgb[2] = static_cast<float>(mean_bgr[0]);
    out.spread = static_cast<float>(spread / kept);
    out.coverage = static_cast<float>(kept) / static_cast<float>(total);
}

bool plane_fits(const rubik_plane &plane, int width, int height, int bytes) {
    if (plane.data == nullptr || plane.pixel_stride < bytes || plane.row_stride < 1) return false;
    const uint64_t row = static_cast<uint64_t>(width - 1) * static_cast<uint64_t>(plane.pixel_stride) +
                         static_cast<uint64_t>(bytes);
    if (static_cast<uint64_t>(plane.row_stride) < row) return false;
    const uint64_t needed = static_cast<uint64_t>(height - 1) * static_cast<uint64_t>(plane.row_stride) + row;
    return static_cast<uint64_t>(plane.length) >= needed;
}

bool fraction(float v) { return std::isfinite(v) && v >= 0.0f && v <= 1.0f; }

}  // namespace

const FrameThresholds &frame_thresholds() {
    static const FrameThresholds thresholds;
    return thresholds;
}

bool frame_is_valid(const rubik_frame &f) {
    if (f.width < 1 || f.height < 1 || f.width > kMaxSide || f.height > kMaxSide) return false;
    if (f.rotation != 0 && f.rotation != 90 && f.rotation != 180 && f.rotation != 270) return false;
    if (!fraction(f.roi_x) || !fraction(f.roi_y) || !std::isfinite(f.roi_width) || !std::isfinite(f.roi_height)) {
        return false;
    }
    if (f.roi_width < 0 || f.roi_height < 0) return false;
    if (f.roi_width > 0 && f.roi_height > 0 &&
        (f.roi_x + f.roi_width > 1.0001f || f.roi_y + f.roi_height > 1.0001f)) {
        return false;
    }
    switch (f.format) {
        case RUBIK_PIXEL_FORMAT_BGRA8:
        case RUBIK_PIXEL_FORMAT_RGBA8: return plane_fits(f.planes[0], f.width, f.height, 4);
        case RUBIK_PIXEL_FORMAT_YUV420: {
            if (f.range != RUBIK_YUV_RANGE_VIDEO && f.range != RUBIK_YUV_RANGE_FULL) return false;
            if (f.matrix != RUBIK_YUV_MATRIX_BT601 && f.matrix != RUBIK_YUV_MATRIX_BT709) return false;
            const int cw = (f.width + 1) / 2, ch = (f.height + 1) / 2;
            return plane_fits(f.planes[0], f.width, f.height, 1) && plane_fits(f.planes[1], cw, ch, 1) &&
                   plane_fits(f.planes[2], cw, ch, 1);
        }
        default: return false;
    }
}

void analyze_frame(const rubik_frame &frame, rubik_frame_analysis &out, const FrameThresholds &limits,
                   FrameMeasures *measures) {
    out = rubik_frame_analysis{};
    FrameMeasures m;
    // Every return path hands the measures over.
    struct Report {
        FrameMeasures &m;
        FrameMeasures *target;
        ~Report() {
            if (target) *target = m;
        }
    } report{m, measures};
    const Working w = read_working(frame);
    out.brightness = mean_luma(w.bgr);
    m.brightness = out.brightness;
    if (out.brightness < limits.low_light) out.quality |= RUBIK_FRAME_LOW_LIGHT;

    Grid grid;
    const bool found = w.bgr.cols >= 16 && w.bgr.rows >= 16 && find_grid(find_stickers(w.bgr), grid);
    if (!found) {
        out.quality |= RUBIK_FRAME_NO_GRID;
        out.sharpness = sharpness(w.bgr);
        m.sharpness = out.sharpness;
        if (out.sharpness < limits.blur) out.quality |= RUBIK_FRAME_BLUR;
        return;
    }
    out.grid_found = 1;

    // Rectify: destination pixel (x, y) of a 3x3 grid of kCell cells -> working image.
    const double side = 3.0 * kCell;
    const cv::Matx33d to_unit(1.0 / side, 0, 0, 0, 1.0 / side, 0, 0, 0, 1);
    const cv::Matx33d rect_to_image = grid.unit_to_image * to_unit;
    cv::Mat rect;
    cv::warpPerspective(w.bgr, rect, cv::Mat(rect_to_image), cv::Size(3 * kCell, 3 * kCell),
                        cv::INTER_LINEAR | cv::WARP_INVERSE_MAP, cv::BORDER_REPLICATE);
    cv::Mat lab;
    cv::cvtColor(rect, lab, cv::COLOR_BGR2Lab);
    int glare_pixels = 0, total_pixels = 0;
    for (int row = 0; row < 3; ++row) {
        for (int col = 0; col < 3; ++col) {
            rubik_cell_sample &cell = out.cells[row * 3 + col];
            sample_cell(rect, lab, row, col, cell, glare_pixels, total_pixels);
            m.max_cell_glare = std::max(m.max_cell_glare, cell.glare);
            if (cell.glare > limits.cell_glare) out.quality |= RUBIK_FRAME_GLARE;
        }
    }
    out.glare = total_pixels ? static_cast<float>(glare_pixels) / static_cast<float>(total_pixels) : 0.0f;
    out.sharpness = sharpness(rect);
    m.sharpness = out.sharpness;
    if (out.sharpness < limits.blur) out.quality |= RUBIK_FRAME_BLUR;

    // Geometry flags, in working pixels.
    const double guide_side = static_cast<double>(std::min(w.bgr.cols, w.bgr.rows));
    const double margin = limits.clipped_margin * guide_side;
    bool skewed = false;
    double nearest_edge = guide_side;
    for (size_t k = 0; k < 4; ++k) {
        const cv::Point2d p = grid.corners[k];
        nearest_edge = std::min({nearest_edge, p.x, p.y, w.bgr.cols - 1 - p.x, w.bgr.rows - 1 - p.y});
        if (p.x < margin || p.y < margin || p.x > w.bgr.cols - 1 - margin || p.y > w.bgr.rows - 1 - margin) {
            out.quality |= RUBIK_FRAME_CLIPPED;
        }
        const cv::Point2d prev = grid.corners[(k + 3) % 4], next = grid.corners[(k + 1) % 4];
        const double angle_error = std::abs(angle_deg(prev - p, next - p) - 90.0);
        m.max_angle_error = std::max(m.max_angle_error, static_cast<float>(angle_error));
        if (angle_error > limits.skew_angle_deg) skewed = true;
    }
    m.corner_margin = static_cast<float>(nearest_edge / guide_side);
    // Foreshortening: the mid-lines joining opposite sides' midpoints.
    const cv::Point2d across = (grid.corners[1] + grid.corners[2] - grid.corners[0] - grid.corners[3]) * 0.5;
    const cv::Point2d down = (grid.corners[3] + grid.corners[2] - grid.corners[0] - grid.corners[1]) * 0.5;
    const double mid_a = std::hypot(across.x, across.y), mid_b = std::hypot(down.x, down.y);
    m.aspect = static_cast<float>(std::min(mid_a, mid_b) / std::max(mid_a, mid_b));
    m.size = static_cast<float>(std::max(mid_a, mid_b) / guide_side);
    if (std::min(mid_a, mid_b) < limits.skew_aspect * std::max(mid_a, mid_b)) skewed = true;
    if (skewed) out.quality |= RUBIK_FRAME_SKEWED;
    // Size by the longer mid-line, so a face seen at an angle is skewed, not small.
    if (std::max(mid_a, mid_b) < limits.too_small * guide_side) out.quality |= RUBIK_FRAME_TOO_SMALL;

    for (size_t k = 0; k < 4; ++k) {
        out.corners[k][0] = static_cast<float>((w.roi_x + (grid.corners[k].x + 0.5) * w.scale) / w.upright_width);
        out.corners[k][1] = static_cast<float>((w.roi_y + (grid.corners[k].y + 0.5) * w.scale) / w.upright_height);
    }
}

}  // namespace rubik::vision
