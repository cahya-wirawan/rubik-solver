// Frame analysis behind rubik_analyze_frame (S3-02, TDD §7.1 step 2): read one camera frame,
// find a cube face's 3x3 grid in the guide region, rectify it, sample each cell's colour, and
// flag what makes the frame unusable. Project code; OpenCV types stay in the .cpp.
#pragma once

#include "rubik/rubik.h"

namespace rubik::vision {

// Thresholds calibrated on the development recordings by scripts/calibrate_scan.py (S3-05,
// TDD §11; evidence in spec/scan/frame-thresholds.json). too_small and the skew pair keep
// their synthetic values: no far or angled recording had a grid found. Change them only with
// calibrate_scan.py --write; keep them in this one place.
struct FrameThresholds {
    float low_light = 0.25f;       // mean luma of the guide region below this: too dark
    float blur = 0.02007f;         // sharpness below this: blurred
    float cell_glare = 0.14f;      // a cell with a larger glare fraction: glare
    float clipped_margin = -0.041f; // a grid corner closer to the guide edge (fraction): clipped
    float too_small = 0.4f;        // grid's longer mid-line under this fraction of the guide side
    float skew_aspect = 0.6f;      // shorter / longer of the grid's two mid-lines below this
                                   // (seen more than about 53 degrees off axis): skewed
    float skew_angle_deg = 40.0f;  // a corner angle further than this from 90 degrees: skewed
};

const FrameThresholds &frame_thresholds();

// Whether `frame` is within the documented ranges (formats, sizes, strides, plane lengths,
// rotation, guide region). rubik_analyze_frame returns INVALID_ARGUMENT when it is not.
bool frame_is_valid(const rubik_frame &frame);

// The raw value behind each quality flag, for calibration (S3-05; `rubik analyze --json`).
// A flag is set when its measure crosses the matching FrameThresholds field. Geometry
// measures are 0 when no grid was found.
struct FrameMeasures {
    float brightness = 0;        // vs low_light
    float sharpness = 0;         // vs blur
    float max_cell_glare = 0;    // vs cell_glare
    float corner_margin = 0;     // nearest grid corner to the guide edge, fraction of the guide's
                                 // shorter side (negative when the fitted grid runs past the guide); vs clipped_margin
    float size = 0;              // longer mid-line / guide's shorter side; vs too_small
    float aspect = 0;            // shorter / longer mid-line; vs skew_aspect
    float max_angle_error = 0;   // largest |corner angle - 90| in degrees; vs skew_angle_deg
};

// Fills `out` for a valid frame, flagging against `limits`; `measures`, if given, receives the
// values the flags were decided on.
void analyze_frame(const rubik_frame &frame, rubik_frame_analysis &out,
                   const FrameThresholds &limits = frame_thresholds(), FrameMeasures *measures = nullptr);

}  // namespace rubik::vision
