#!/usr/bin/env python3
"""Minimal OpenCV build for the scanner (S3-01, decision D-017).

Fetches OpenCV at a pinned commit, checks the commit, and builds only the modules the scanner
uses (core, imgproc) as static libraries with no optional dependencies and no downloads.

    python3 scripts/build_opencv.py host    # this machine: deps/opencv/host (CMake core build)
    python3 scripts/build_opencv.py apple   # macOS + iOS device + iOS simulator, merged into
                                            # deps/opencv/OpenCV.xcframework (Swift package, app)
    python3 scripts/build_opencv.py licence # rewrite licenses/opencv.txt from the pinned source
    python3 scripts/build_opencv.py check   # exit 1 if a build or licenses/opencv.txt is stale

Output goes to deps/opencv (not removed by `make clean`). A stamp file records the pin and the
options; a build is redone only when they change. Apple slices are arm64 only.
"""
import hashlib
import json
import os
import platform
import shutil
import subprocess
import sys

VERSION = "4.14.0"
COMMIT = "0654a42e19215ef25b1d367d822f3c630447e7c7"  # tag 4.14.0, released 2026-07-19
REPO = "https://github.com/opencv/opencv.git"
MODULES = ["core", "imgproc"]
IOS_DEPLOYMENT_TARGET = "26.0"  # D-006; keep equal to ios/project.yml and Package.swift
MACOS_DEPLOYMENT_TARGET = "14.0"  # Package.swift .macOS(.v14)

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEPS = os.path.join(ROOT, "deps", "opencv")
SOURCE = os.path.join(DEPS, "src-" + VERSION)
XCFRAMEWORK = os.path.join(DEPS, "OpenCV.xcframework")

# Everything optional is off: the scanner needs plain CPU image processing only. Anything that
# would download at configure time (IPP, KleidiCV, ADE...) must stay off so the build is
# reproducible offline from the pinned source.
OPTIONS = {
    "BUILD_LIST": ",".join(MODULES),
    "BUILD_SHARED_LIBS": "OFF",
    "BUILD_TESTS": "OFF",
    "BUILD_PERF_TESTS": "OFF",
    "BUILD_EXAMPLES": "OFF",
    "BUILD_DOCS": "OFF",
    "BUILD_opencv_apps": "OFF",
    "BUILD_JAVA": "OFF",
    "BUILD_OBJC": "OFF",
    "BUILD_opencv_python3": "OFF",
    "BUILD_ZLIB": "OFF",  # the system zlib (libz on Apple, zlib1g-dev on Linux)
    "CV_TRACE": "OFF",
    "OPENCV_GENERATE_PKGCONFIG": "OFF",
    # Image files and video come from the app (AVFoundation), never from OpenCV.
    "WITH_AVFOUNDATION": "OFF",
    "WITH_AVIF": "OFF",
    "WITH_FFMPEG": "OFF",
    "WITH_FLATBUFFERS": "OFF",
    "WITH_GSTREAMER": "OFF",
    "WITH_IMGCODEC_GIF": "OFF",
    "WITH_IMGCODEC_HDR": "OFF",
    "WITH_IMGCODEC_PFM": "OFF",
    "WITH_IMGCODEC_PXM": "OFF",
    "WITH_IMGCODEC_SUNRASTER": "OFF",
    "WITH_JASPER": "OFF",
    "WITH_JPEG": "OFF",
    "WITH_OBSENSOR": "OFF",
    "WITH_OPENEXR": "OFF",
    "WITH_OPENJPEG": "OFF",
    "WITH_PNG": "OFF",
    "WITH_QUIRC": "OFF",
    "WITH_SPNG": "OFF",
    "WITH_TIFF": "OFF",
    "WITH_V4L": "OFF",
    "WITH_WEBP": "OFF",
    "WITH_ADE": "OFF",
    # The Carotene NEON HAL is on by default for ARM macOS/Linux but not iOS: keep it off so
    # the code tested on a Mac is the code that runs on the phone.
    "WITH_CAROTENE": "OFF",
    "WITH_EIGEN": "OFF",
    "WITH_IPP": "OFF",
    "WITH_ITT": "OFF",
    "WITH_KLEIDICV": "OFF",
    "WITH_LAPACK": "OFF",
    "WITH_OPENCL": "OFF",
    "WITH_OPENMP": "OFF",
    "WITH_PROTOBUF": "OFF",
    "WITH_TBB": "OFF",
    "WITH_VA": "OFF",
    "WITH_VULKAN": "OFF",
    "CMAKE_BUILD_TYPE": "Release",
}

# Apple slices: name, extra CMake options.
APPLE_SLICES = [
    ("macos", {
        "CMAKE_OSX_ARCHITECTURES": "arm64",
        "CMAKE_OSX_DEPLOYMENT_TARGET": MACOS_DEPLOYMENT_TARGET,
    }),
    ("ios", {
        "CMAKE_SYSTEM_NAME": "iOS",
        "CMAKE_OSX_SYSROOT": "iphoneos",
        "CMAKE_OSX_ARCHITECTURES": "arm64",
        "CMAKE_OSX_DEPLOYMENT_TARGET": IOS_DEPLOYMENT_TARGET,
    }),
    ("ios-simulator", {
        "CMAKE_SYSTEM_NAME": "iOS",
        "CMAKE_OSX_SYSROOT": "iphonesimulator",
        "CMAKE_OSX_ARCHITECTURES": "arm64",
        "CMAKE_OSX_DEPLOYMENT_TARGET": IOS_DEPLOYMENT_TARGET,
    }),
]


def run(cmd, **kwargs):
    print("+ " + " ".join(cmd), flush=True)
    subprocess.run(cmd, check=True, **kwargs)


def fingerprint(target, extra=None):
    """Everything that changes the output: the pin, the options, this script's slices."""
    data = {"commit": COMMIT, "options": OPTIONS, "target": target, "extra": extra,
            "cxx": os.environ.get("CXX", ""), "cc": os.environ.get("CC", "")}
    return hashlib.sha256(json.dumps(data, sort_keys=True).encode()).hexdigest()


def stamp_ok(directory, value):
    path = os.path.join(directory, ".stamp")
    return os.path.isfile(path) and open(path).read().strip() == value


def write_stamp(directory, value):
    with open(os.path.join(directory, ".stamp"), "w") as f:
        f.write(value + "\n")


def fetch_source():
    if os.path.isdir(os.path.join(SOURCE, ".git")):
        head = subprocess.run(["git", "-C", SOURCE, "rev-parse", "HEAD"], check=True,
                              capture_output=True, text=True).stdout.strip()
        if head == COMMIT:
            return
        shutil.rmtree(SOURCE)
    os.makedirs(SOURCE)
    run(["git", "-C", SOURCE, "init", "-q"])
    run(["git", "-C", SOURCE, "fetch", "-q", "--depth", "1", REPO, COMMIT])
    run(["git", "-C", SOURCE, "checkout", "-q", "FETCH_HEAD"])
    head = subprocess.run(["git", "-C", SOURCE, "rev-parse", "HEAD"], check=True,
                          capture_output=True, text=True).stdout.strip()
    if head != COMMIT:
        sys.exit("error: fetched {} but the pin is {}".format(head, COMMIT))


def cmake_build(name, extra):
    build = os.path.join(DEPS, "build-" + name)
    prefix = os.path.join(DEPS, name)
    shutil.rmtree(build, ignore_errors=True)
    shutil.rmtree(prefix, ignore_errors=True)
    options = dict(OPTIONS, **extra)
    options["CMAKE_INSTALL_PREFIX"] = prefix
    run(["cmake", "-S", SOURCE, "-B", build, "-Wno-dev"]
        + ["-D{}={}".format(k, v) for k, v in sorted(options.items())])
    # OpenCV keeps whatever it downloads in <source>/.cache (it always creates a .gitignore there).
    for root, _, files in os.walk(os.path.join(SOURCE, ".cache")):
        if [f for f in files if f != ".gitignore"]:
            sys.exit("error: the configure step downloaded into {}; switch that dependency off "
                     "in OPTIONS".format(root))
    run(["cmake", "--build", build, "-j", str(os.cpu_count() or 4), "--target", "install"])
    shutil.rmtree(build)
    return prefix


def static_libraries(prefix):
    libs = []
    for root, _, files in os.walk(os.path.join(prefix, "lib")):
        libs += [os.path.join(root, f) for f in sorted(files) if f.endswith(".a")]
    return libs


def build_host():
    prefix = os.path.join(DEPS, "host")
    value = fingerprint("host", platform.system() + "-" + platform.machine())
    if stamp_ok(prefix, value):
        print("OpenCV {} host build is current: {}".format(VERSION, prefix))
        return
    fetch_source()
    extra = {}
    if platform.system() == "Darwin":
        extra = {"CMAKE_OSX_ARCHITECTURES": platform.machine(),
                 "CMAKE_OSX_DEPLOYMENT_TARGET": MACOS_DEPLOYMENT_TARGET}
    cmake_build("host", extra)
    write_stamp(prefix, value)


def build_apple():
    value = fingerprint("apple", APPLE_SLICES)
    if stamp_ok(XCFRAMEWORK, value):
        print("OpenCV {} xcframework is current: {}".format(VERSION, XCFRAMEWORK))
        return
    fetch_source()
    args = []
    for name, extra in APPLE_SLICES:
        prefix = cmake_build("apple-" + name, extra)
        merged = os.path.join(prefix, "libopencv.a")
        run(["libtool", "-static", "-no_warning_for_no_symbols", "-o", merged]
            + static_libraries(prefix))
        args += ["-library", merged, "-headers", os.path.join(prefix, "include", "opencv4")]
    shutil.rmtree(XCFRAMEWORK, ignore_errors=True)
    run(["xcodebuild", "-create-xcframework"] + args + ["-output", XCFRAMEWORK])
    write_stamp(XCFRAMEWORK, value)


# Licence texts for the code these modules link: OpenCV itself and Berkeley SoftFloat (inside
# core). The build installs share/licenses/opencv4 for the 3rdparty code it configured; with
# these options that is SoftFloat plus dlpack, whose header only the Python bindings use.
LICENCE_FILE = os.path.join(ROOT, "licenses", "opencv.txt")


def licence_text():
    def read(*parts):
        with open(os.path.join(SOURCE, *parts)) as f:
            return f.read().strip()

    parts = [
        "OpenCV {} (modules core and imgproc), commit {}".format(VERSION, COMMIT),
        read("COPYRIGHT"),
        read("LICENSE"),
        "Berkeley SoftFloat (OpenCV modules/core/3rdparty/SoftFloat)",
        read("modules", "core", "3rdparty", "SoftFloat", "COPYING.txt"),
    ]
    return "\n\n".join(parts) + "\n"


def write_licence():
    fetch_source()
    with open(LICENCE_FILE, "w") as f:
        f.write(licence_text())
    print("wrote " + os.path.relpath(LICENCE_FILE, ROOT))


def check():
    stale = []
    if os.path.isdir(SOURCE):
        current = open(LICENCE_FILE).read() if os.path.isfile(LICENCE_FILE) else ""
        if current != licence_text():
            stale.append("licenses/opencv.txt (run python3 scripts/build_opencv.py licence)")
    if not stamp_ok(os.path.join(DEPS, "host"),
                    fingerprint("host", platform.system() + "-" + platform.machine())):
        stale.append("host")
    if platform.system() == "Darwin" and not stamp_ok(XCFRAMEWORK,
                                                     fingerprint("apple", APPLE_SLICES)):
        stale.append("apple")
    if stale:
        print("OpenCV build missing or stale: {} (run make opencv)".format(", ".join(stale)))
        return 1
    print("OpenCV {} builds are current".format(VERSION))
    return 0


def main(argv):
    if len(argv) != 2 or argv[1] not in ("host", "apple", "licence", "check"):
        print(__doc__.strip())
        return 2
    if argv[1] == "check":
        return check()
    if argv[1] == "licence":
        write_licence()
    elif argv[1] == "host":
        build_host()
    else:
        build_apple()
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
