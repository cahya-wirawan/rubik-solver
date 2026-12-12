// Scanner image processing (TDD §8, milestone M3). S3-01 adds the OpenCV dependency; the
// frame analysis itself (analyzeFrame, S3-02) builds on it. OpenCV types stay inside the .cpp
// files so callers and the C API never see them.
#pragma once

#include <string>

namespace rubik::vision {

// The linked OpenCV version, for example "4.14.0".
std::string opencv_version();

// The OpenCV modules compiled into this build, comma-separated ("core,imgproc"). The build
// links only what the scanner uses (decision D-017); a test pins the list.
std::string opencv_modules();

}  // namespace rubik::vision
