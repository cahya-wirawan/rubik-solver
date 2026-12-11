// OpenCV dependency (S3-01, D-017): the pinned version and module set, and a smoke run of the
// operations frame analysis (S3-02) is built from, on a synthetic picture of one cube face.
#include <opencv2/core.hpp>
#include <opencv2/imgproc.hpp>

#include <cstdlib>
#include <vector>

#include "check.h"
#include "vision.h"

using rubik::vision::opencv_modules;
using rubik::vision::opencv_version;

TEST_CASE("vision: the pinned OpenCV with only the scanner's modules") {
    CHECK_EQ(opencv_version(), std::string("4.14.0"));
    CHECK_EQ(opencv_version(), std::string(CV_VERSION));  // headers match the library
    CHECK_EQ(opencv_modules(), std::string("core,imgproc"));
}

namespace {

// A 3x3 grid of coloured stickers (BGR) on a dark body, rotated by `angle` degrees.
cv::Mat synthetic_face(double angle) {
    const cv::Scalar colours[9] = {{255, 255, 255}, {0, 0, 200}, {0, 160, 0},     // white red green
                                   {0, 220, 255},   {200, 0, 0}, {0, 120, 255},   // yellow blue orange
                                   {255, 255, 255}, {0, 0, 200}, {0, 160, 0}};
    cv::Mat image(400, 400, CV_8UC3, cv::Scalar(30, 30, 30));
    for (int row = 0; row < 3; ++row)
        for (int col = 0; col < 3; ++col)
            cv::rectangle(image, cv::Rect(70 + col * 90, 70 + row * 90, 80, 80), colours[row * 3 + col], cv::FILLED);
    const cv::Mat rotation = cv::getRotationMatrix2D(cv::Point2f(200, 200), angle, 1.0);
    cv::Mat rotated;
    cv::warpAffine(image, rotated, rotation, image.size(), cv::INTER_LINEAR, cv::BORDER_CONSTANT,
                   cv::Scalar(30, 30, 30));
    return rotated;
}

// The sticker quadrilaterals: edges, contours, polygon approximation.
std::vector<std::vector<cv::Point>> stickers(const cv::Mat &bgr) {
    // A sticker is anything clearly brighter than the body in at least one channel (blue is
    // too dark in grey for one threshold).
    cv::Mat blurred, edges;
    cv::GaussianBlur(bgr, blurred, cv::Size(5, 5), 0);
    std::vector<cv::Mat> channels;
    cv::split(blurred, channels);
    edges = cv::Mat::zeros(bgr.size(), CV_8U);
    for (const auto &channel : channels) {
        cv::Mat bright;
        cv::threshold(channel, bright, 90, 255, cv::THRESH_BINARY);
        cv::bitwise_or(edges, bright, edges);
    }
    std::vector<std::vector<cv::Point>> contours, quads;
    cv::findContours(edges, contours, cv::RETR_EXTERNAL, cv::CHAIN_APPROX_SIMPLE);
    for (const auto &contour : contours) {
        std::vector<cv::Point> polygon;
        cv::approxPolyDP(contour, polygon, 0.05 * cv::arcLength(contour, true), true);
        if (polygon.size() == 4 && cv::contourArea(polygon) > 2000) quads.push_back(polygon);
    }
    return quads;
}

double sharpness(const cv::Mat &bgr) {
    cv::Mat grey, laplacian;
    cv::cvtColor(bgr, grey, cv::COLOR_BGR2GRAY);
    cv::Laplacian(grey, laplacian, CV_64F);
    cv::Scalar mean, deviation;
    cv::meanStdDev(laplacian, mean, deviation);
    return deviation[0] * deviation[0];
}

}  // namespace

TEST_CASE("vision: finds nine stickers in a rotated synthetic face") {
    for (const double angle : {0.0, 12.0, -25.0}) {
        CHECK_EQ(stickers(synthetic_face(angle)).size(), size_t{9});
    }
}

TEST_CASE("vision: rectifies the face and reads colours in CIELAB") {
    const double angle = 20.0;
    const cv::Mat face = synthetic_face(angle);
    // The grid's outer corners, rotated like the picture, mapped back onto a 300x300 square.
    const cv::Mat rotation = cv::getRotationMatrix2D(cv::Point2f(200, 200), angle, 1.0);
    std::vector<cv::Point2f> corners = {{70, 70}, {340, 70}, {340, 340}, {70, 340}};
    cv::transform(corners, corners, rotation);
    const std::vector<cv::Point2f> square = {{0, 0}, {300, 0}, {300, 300}, {0, 300}};
    cv::Mat flat;
    cv::warpPerspective(face, flat, cv::getPerspectiveTransform(corners, square), cv::Size(300, 300));
    cv::Mat lab;
    cv::cvtColor(flat, lab, cv::COLOR_BGR2Lab);
    // Centre of each sticker cell: white is bright and neutral, red has a > 0, blue has b < 0.
    const auto sample = [&lab](int row, int col) { return lab.at<cv::Vec3b>(row * 100 + 45, col * 100 + 45); };
    const cv::Vec3b white = sample(0, 0), red = sample(0, 1), blue = sample(1, 1);
    CHECK(white[0] > 240);
    CHECK(std::abs(int(white[1]) - 128) < 4 && std::abs(int(white[2]) - 128) < 4);
    CHECK(int(red[1]) > 128 + 40);
    CHECK(int(blue[2]) < 128 - 40);
}

TEST_CASE("vision: a blurred frame scores lower sharpness") {
    const cv::Mat face = synthetic_face(0.0);
    cv::Mat blurred;
    cv::GaussianBlur(face, blurred, cv::Size(15, 15), 0);
    CHECK(sharpness(blurred) < sharpness(face) / 4);
}
