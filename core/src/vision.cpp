#include "vision.h"

#include <opencv2/core.hpp>
#include <opencv2/opencv_modules.hpp>

namespace rubik::vision {

// From the library, not the header, so a header/library mismatch shows up in the tests.
std::string opencv_version() { return cv::getVersionString(); }

std::string opencv_modules() {
    std::string modules;
    const auto add = [&modules](const char *name) {
        if (!modules.empty()) modules += ',';
        modules += name;
    };
#ifdef HAVE_OPENCV_CORE
    add("core");
#endif
#ifdef HAVE_OPENCV_IMGPROC
    add("imgproc");
#endif
#ifdef HAVE_OPENCV_GEOMETRY
    add("geometry");
#endif
#ifdef HAVE_OPENCV_CALIB3D
    add("calib3d");
#endif
#ifdef HAVE_OPENCV_FEATURES2D
    add("features2d");
#endif
#ifdef HAVE_OPENCV_IMGCODECS
    add("imgcodecs");
#endif
#ifdef HAVE_OPENCV_VIDEOIO
    add("videoio");
#endif
#ifdef HAVE_OPENCV_HIGHGUI
    add("highgui");
#endif
#ifdef HAVE_OPENCV_DNN
    add("dnn");
#endif
    return modules;
}

}  // namespace rubik::vision
