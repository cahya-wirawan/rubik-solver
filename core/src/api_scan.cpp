// C interface of the scan state: rubik_build_state (S3-04), rubik_preview_face (S3-07) and
// rubik_frames_stable (S3-08). Project code.
#include <array>
#include <optional>
#include <vector>

#include "color_classification.h"
#include "rubik/rubik.h"

extern "C" rubik_status rubik_build_state(const rubik_face_capture faces[6], rubik_scan_state *out) {
    try {
        if (faces == nullptr || out == nullptr) return RUBIK_STATUS_INVALID_ARGUMENT;
        static const char kOrder[] = "URFDLB";
        std::array<rubik::vision::FaceSamples, 6> samples;
        for (size_t f = 0; f < 6; ++f) {
            const rubik_face_capture &face = faces[f];
            if (face.frames == nullptr || face.frame_count == 0 || face.frame_count > RUBIK_MAX_FACE_FRAMES ||
                face.quarter_turns < 0 || face.quarter_turns > 3) {
                return RUBIK_STATUS_INVALID_ARGUMENT;
            }
            const std::vector<rubik_frame_analysis> frames(face.frames, face.frames + face.frame_count);
            rubik::vision::FaceSamples combined;
            if (!rubik::vision::combine_frames(frames, combined)) return RUBIK_STATUS_INVALID_ARGUMENT;
            samples[f] = rubik::vision::rotate_clockwise(combined, face.quarter_turns);
        }
        const rubik::vision::CubeReading reading = rubik::vision::classify(samples);
        rubik_scan_state result{};
        for (size_t f = 0; f < 6; ++f) {
            for (size_t c = 0; c < RUBIK_GRID_CELLS; ++c) {
                const auto &s = reading.stickers[f][c];
                const size_t k = f * RUBIK_GRID_CELLS + c;
                result.facelets[k] = kOrder[s.colour];
                result.runner_up[k] = s.runner_up < 0 ? kOrder[f] : kOrder[s.runner_up];
                result.confidence[k] = static_cast<float>(s.confidence);
                if (!s.resolved) {
                    result.hints[k] |= RUBIK_STICKER_UNRESOLVED;
                    ++result.unresolved_count;
                }
                ++result.colour_counts[s.colour];
            }
            if (reading.similar_centre[f]) result.similar_centres |= 1u << f;
        }
        *out = result;
        return RUBIK_STATUS_OK;
    } catch (...) {
        return RUBIK_STATUS_INTERNAL_ERROR;
    }
}

extern "C" rubik_status rubik_preview_face(const rubik_face_capture *face, int32_t face_index, const float anchors[6][3],
                                           uint32_t known, rubik_face_preview *out) {
    try {
        if (face == nullptr || out == nullptr || face->frames == nullptr || face->frame_count == 0 ||
            face->frame_count > RUBIK_MAX_FACE_FRAMES || face_index < 0 || face_index > 5 || (known & ~0x3fu) != 0 ||
            (anchors == nullptr && known != 0)) {
            return RUBIK_STATUS_INVALID_ARGUMENT;
        }
        const std::vector<rubik_frame_analysis> frames(face->frames, face->frames + face->frame_count);
        rubik::vision::FaceSamples samples;
        if (!rubik::vision::combine_frames(frames, samples)) return RUBIK_STATUS_INVALID_ARGUMENT;
        std::array<std::optional<rubik::vision::Lab>, 6> known_anchors;
        for (size_t k = 0; k < 6; ++k) {
            if (known & (1u << k)) known_anchors[k] = rubik::vision::Lab{anchors[k][0], anchors[k][1], anchors[k][2]};
        }
        const auto reading =
            rubik::vision::classify_tentative(samples, static_cast<size_t>(face_index), known_anchors);
        static const char kOrder[] = "URFDLB";
        rubik_face_preview result{};
        for (size_t c = 0; c < RUBIK_GRID_CELLS; ++c) {
            result.letters[c] = reading[c].resolved ? kOrder[reading[c].colour] : '?';
            result.confidence[c] = reading[c].resolved ? static_cast<float>(reading[c].confidence) : 0.0f;
        }
        const auto &centre = samples[RUBIK_GRID_CELLS / 2];
        const rubik::vision::ClassifierLimits limits;
        for (size_t k = 0; k < 6; ++k) {
            if (known_anchors[k] && static_cast<int32_t>(k) != face_index &&
                rubik::vision::ciede2000(centre, *known_anchors[k]) < limits.similar_centres) {
                result.same_centre_as |= 1u << k;
            }
        }
        result.centre_lab[0] = static_cast<float>(centre.l);
        result.centre_lab[1] = static_cast<float>(centre.a);
        result.centre_lab[2] = static_cast<float>(centre.b);
        *out = result;
        return RUBIK_STATUS_OK;
    } catch (...) {
        return RUBIK_STATUS_INTERNAL_ERROR;
    }
}

extern "C" rubik_status rubik_frames_stable(const rubik_frame_analysis *previous, const rubik_frame_analysis *current,
                                            int32_t *stable) {
    try {
        if (previous == nullptr || current == nullptr || stable == nullptr) return RUBIK_STATUS_INVALID_ARGUMENT;
        *stable = rubik::vision::frames_stable(*previous, *current) ? 1 : 0;
        return RUBIK_STATUS_OK;
    } catch (...) {
        return RUBIK_STATUS_INTERNAL_ERROR;
    }
}

extern "C" rubik_status rubik_check_centre(const float centre[3], int32_t face_index, const float anchors[6][3],
                                           uint32_t known, rubik_centre_check *out) {
    try {
        if (centre == nullptr || out == nullptr || face_index < 0 || face_index > 5 || (known & ~0x3fu) != 0 ||
            (anchors == nullptr && known != 0)) {
            return RUBIK_STATUS_INVALID_ARGUMENT;
        }
        std::array<std::optional<rubik::vision::Lab>, 6> known_anchors;
        for (size_t k = 0; k < 6; ++k) {
            if (known & (1u << k)) known_anchors[k] = rubik::vision::Lab{anchors[k][0], anchors[k][1], anchors[k][2]};
        }
        const auto result = rubik::vision::check_centre(rubik::vision::Lab{centre[0], centre[1], centre[2]},
                                                        static_cast<size_t>(face_index), known_anchors);
        rubik_centre_check check{};
        check.verdict = result.verdict == rubik::vision::CentreVerdict::ok       ? RUBIK_CENTRE_OK
                        : result.verdict == rubik::vision::CentreVerdict::wrong ? RUBIK_CENTRE_WRONG
                                                                                : RUBIK_CENTRE_UNSURE;
        check.looks_like = result.looks_like;
        *out = check;
        return RUBIK_STATUS_OK;
    } catch (...) {
        return RUBIK_STATUS_INTERNAL_ERROR;
    }
}
