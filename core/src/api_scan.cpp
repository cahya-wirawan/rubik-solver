// C interface of the scan state: rubik_build_state (S3-04). Project code.
#include <array>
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
