// rubik_suggest_fixes and rubik_explain_unsolvable (TDD §7.2).
#include "fixes.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <cstring>
#include <string>
#include <unordered_set>

namespace rubik {
namespace {

constexpr int kStickersPerFace = 9;
constexpr int kCentreOffset = 4;

bool is_centre(int index) { return index % kStickersPerFace == kCentreOffset; }

// Legal and solvable, given that the alphabet and centres are already known to be right.
bool legal(const Facelets &f) {
    const auto cube = to_cubies(f);
    return cube && is_solvable(*cube);
}

struct Ranked {
    rubik_fix fix;
    float score;  // mean confidence of the changed stickers; 0 without confidence
    size_t order; // enumeration order, the last tie-break
};

bool better(const Ranked &a, const Ranked &b) {
    if (a.score != b.score) return a.score < b.score;
    if (a.fix.changed_count != b.fix.changed_count) return a.fix.changed_count < b.fix.changed_count;
    return a.order < b.order;
}

bool same_rank(const Ranked &a, const Ranked &b) {
    return a.score == b.score && a.fix.changed_count == b.fix.changed_count;
}

class Collector {
public:
    Collector(const Facelets &original, const float *confidence) : original_(original), confidence_(confidence) {}

    // Records `candidate` if it is legal. `fix` carries kind and parameters.
    void offer(rubik_fix fix, const Facelets &candidate) {
        const size_t order = order_++;
        if (!legal(candidate)) return;
        float sum = 0;
        for (int i = 0; i < kFaceletCount; ++i) {
            if (candidate[static_cast<size_t>(i)] == original_[static_cast<size_t>(i)]) continue;
            if (fix.changed_count < RUBIK_MAX_FIX_CHANGES) fix.changed[fix.changed_count++] = static_cast<uint8_t>(i);
            if (confidence_) sum += confidence_[i];
        }
        if (fix.changed_count == 0) return;
        std::memcpy(fix.facelets, candidate.data(), kFaceletCount);
        const float score = confidence_ ? sum / static_cast<float>(fix.changed_count) : 0.0f;
        found_.push_back({fix, score, order});
    }

    std::vector<rubik_fix> ranked(uint32_t &tied_count) {
        std::sort(found_.begin(), found_.end(), better);
        std::vector<rubik_fix> result;
        std::vector<const Ranked *> kept;
        std::unordered_set<std::string> seen;
        for (const Ranked &r : found_) {
            if (!seen.insert(std::string(r.fix.facelets, kFaceletCount)).second) continue;
            result.push_back(r.fix);
            kept.push_back(&r);
        }
        tied_count = 0;
        for (const Ranked *r : kept) {
            if (!same_rank(*r, *kept.front())) break;
            ++tied_count;
        }
        return result;
    }

private:
    const Facelets &original_;
    const float *confidence_;
    std::vector<Ranked> found_;
    size_t order_ = 0;
};

rubik_fix blank(rubik_fix_kind kind) {
    rubik_fix fix;
    std::memset(&fix, 0, sizeof(fix));
    fix.kind = kind;
    return fix;
}

Facelets rotated(const Facelets &f, int face, int quarter_turns) {
    Facelets out = f;
    const size_t base = static_cast<size_t>(face * kStickersPerFace);
    for (int t = 0; t < quarter_turns; ++t) {
        const Facelets before = out;
        for (size_t r = 0; r < 3; ++r) {
            for (size_t c = 0; c < 3; ++c) out[base + 3 * r + c] = before[base + 3 * (2 - c) + r];
        }
    }
    return out;
}

}  // namespace

std::vector<rubik_fix> fix_candidates(const Facelets &facelets, const float *confidence, uint32_t &tied_count) {
    tied_count = 0;
    std::array<int, 6> counts{};
    for (int i = 0; i < kFaceletCount; ++i) {
        const auto face = kFaceLetters.find(facelets[static_cast<size_t>(i)]);
        if (face == std::string_view::npos) return {};
        ++counts[face];
    }
    for (size_t face = 0; face < 6; ++face) {
        if (facelets[face * kStickersPerFace + kCentreOffset] != kFaceLetters[face]) return {};
    }
    if (legal(facelets)) return {};

    Collector collector(facelets, confidence);
    int over = -1, under = -1, off = 0;
    for (int face = 0; face < 6; ++face) {
        const int n = counts[static_cast<size_t>(face)];
        if (n == kStickersPerFace) continue;
        ++off;
        if (n == kStickersPerFace + 1) over = face;
        if (n == kStickersPerFace - 1) under = face;
    }

    if (off == 2 && over >= 0 && under >= 0) {
        const char from = kFaceLetters[static_cast<size_t>(over)], to = kFaceLetters[static_cast<size_t>(under)];
        for (int i = 0; i < kFaceletCount; ++i) {
            if (is_centre(i) || facelets[static_cast<size_t>(i)] != from) continue;
            Facelets candidate = facelets;
            candidate[static_cast<size_t>(i)] = to;
            rubik_fix fix = blank(RUBIK_FIX_RECOLOR);
            fix.positions[0] = static_cast<uint8_t>(i);
            fix.symbol = static_cast<uint8_t>(to);
            collector.offer(fix, candidate);
        }
    } else if (off == 0) {
        for (int a = 0; a < kFaceletCount; ++a) {
            if (is_centre(a)) continue;
            for (int b = a + 1; b < kFaceletCount; ++b) {
                if (is_centre(b) || facelets[static_cast<size_t>(a)] == facelets[static_cast<size_t>(b)]) continue;
                Facelets candidate = facelets;
                std::swap(candidate[static_cast<size_t>(a)], candidate[static_cast<size_t>(b)]);
                rubik_fix fix = blank(RUBIK_FIX_SWAP);
                fix.positions[0] = static_cast<uint8_t>(a);
                fix.positions[1] = static_cast<uint8_t>(b);
                collector.offer(fix, candidate);
            }
        }
        for (int face = 0; face < 6; ++face) {
            for (int turns = 1; turns <= 3; ++turns) {
                rubik_fix fix = blank(RUBIK_FIX_ROTATE_FACE);
                fix.symbol = static_cast<uint8_t>(kFaceLetters[static_cast<size_t>(face)]);
                fix.quarter_turns = static_cast<uint8_t>(turns);
                collector.offer(fix, rotated(facelets, face, turns));
            }
        }
    }
    return collector.ranked(tied_count);
}

}  // namespace rubik

namespace {

void add_piece(rubik_correction &c, const uint8_t *slots, size_t n) {
    for (size_t i = 0; i < n; ++i) c.positions[c.position_count++] = slots[i];
}

}  // namespace

extern "C" rubik_status rubik_suggest_fixes(const char *facelets, size_t length, const float *confidence,
                                            rubik_fix_result *out) {
    if (!out || (!facelets && length > 0)) return RUBIK_STATUS_INVALID_ARGUMENT;
    if (confidence) {
        for (int i = 0; i < rubik::kFaceletCount; ++i) {
            if (!(confidence[i] >= 0.0f && confidence[i] <= 1.0f)) return RUBIK_STATUS_INVALID_ARGUMENT;
        }
    }
    try {
        std::memset(out, 0, sizeof(*out));
        const auto f = rubik::facelets_from_string({facelets ? facelets : "", length});
        if (!f) return RUBIK_STATUS_OK;
        uint32_t tied = 0;
        const auto all = rubik::fix_candidates(*f, confidence, tied);
        out->candidate_count = static_cast<uint32_t>(all.size());
        out->tied_count = tied;
        out->fix_count = static_cast<uint32_t>(std::min<size_t>(all.size(), RUBIK_MAX_FIXES));
        for (uint32_t i = 0; i < out->fix_count; ++i) out->fixes[i] = all[i];
        return RUBIK_STATUS_OK;
    } catch (...) {
        return RUBIK_STATUS_INTERNAL_ERROR;
    }
}

extern "C" rubik_status rubik_explain_unsolvable(const char *facelets, size_t length, rubik_unsolvable_help *out) {
    if (!out || (!facelets && length > 0)) return RUBIK_STATUS_INVALID_ARGUMENT;
    try {
        std::memset(out, 0, sizeof(*out));
        rubik_validation v;
        if (rubik_validate(facelets, length, &v) != RUBIK_STATUS_OK || v.failure_count == 0) return RUBIK_STATUS_OK;
        for (uint32_t i = 0; i < v.failure_count; ++i) {
            const rubik_failure_kind k = v.failures[i].kind;
            if (k != RUBIK_FAILURE_EDGE_FLIP && k != RUBIK_FAILURE_CORNER_TWIST && k != RUBIK_FAILURE_PARITY) {
                return RUBIK_STATUS_OK;  // steps 1-2 failed: a misread, not a physical problem
            }
        }
        auto cube = *rubik::to_cubies(*rubik::facelets_from_string({facelets, length}));

        if (const int twist = rubik::twist_sum(cube); twist != 0) {
            // Clockwise adds one to the orientation; make the sum a multiple of three.
            const int turns = 3 - twist;
            cube.co[rubik::URF] = static_cast<uint8_t>((cube.co[rubik::URF] + turns) % 3);
            rubik_correction &c = out->corrections[out->correction_count++];
            c.kind = RUBIK_CORRECTION_TWIST_CORNER;
            c.pieces[0] = rubik::URF;
            c.quarter_turns = static_cast<uint8_t>(turns);
            add_piece(c, rubik::kCornerFacelets[rubik::URF].data(), 3);
        }
        if (rubik::flip_sum(cube) != 0) {
            cube.eo[rubik::UF] ^= 1;
            rubik_correction &c = out->corrections[out->correction_count++];
            c.kind = RUBIK_CORRECTION_FLIP_EDGE;
            c.pieces[0] = rubik::UF;
            add_piece(c, rubik::kEdgeFacelets[rubik::UF].data(), 2);
        }
        if (rubik::corner_parity(cube) != rubik::edge_parity(cube)) {
            std::swap(cube.ep[rubik::UF], cube.ep[rubik::UR]);
            std::swap(cube.eo[rubik::UF], cube.eo[rubik::UR]);
            rubik_correction &c = out->corrections[out->correction_count++];
            c.kind = RUBIK_CORRECTION_SWAP_EDGES;
            c.pieces[0] = rubik::UF;
            c.pieces[1] = rubik::UR;
            add_piece(c, rubik::kEdgeFacelets[rubik::UF].data(), 2);
            add_piece(c, rubik::kEdgeFacelets[rubik::UR].data(), 2);
        }
        if (!rubik::is_solvable(cube)) return RUBIK_STATUS_INTERNAL_ERROR;
        const rubik::Facelets fixed = rubik::to_facelets(cube);
        std::memcpy(out->facelets, fixed.data(), rubik::kFaceletCount);
        return RUBIK_STATUS_OK;
    } catch (...) {
        return RUBIK_STATUS_INTERNAL_ERROR;
    }
}
