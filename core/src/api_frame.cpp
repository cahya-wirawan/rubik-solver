// C interface of frame analysis: rubik_analyze_frame (S3-02). Project code.
#include "frame_analysis.h"
#include "rubik/rubik.h"

extern "C" rubik_status rubik_analyze_frame(const rubik_frame *frame, rubik_frame_analysis *out) {
    try {
        if (frame == nullptr || out == nullptr || !rubik::vision::frame_is_valid(*frame)) {
            return RUBIK_STATUS_INVALID_ARGUMENT;
        }
        rubik_frame_analysis result;
        rubik::vision::analyze_frame(*frame, result);
        *out = result;
        return RUBIK_STATUS_OK;
    } catch (...) {
        return RUBIK_STATUS_INTERNAL_ERROR;
    }
}
