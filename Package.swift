// swift-tools-version:5.9
//
// Swift package that compiles the C++ core and wraps its C interface for the iOS app
// (Implementation Plan §4.4). The package lives at the repository root because SwiftPM
// target paths must be inside the package directory, and the core sources stay in core/
// where CMake also builds them.
import PackageDescription

let package = Package(
    name: "RubikCore",
    platforms: [.iOS("26.0"), .macOS(.v14)],
    products: [
        .library(name: "RubikCore", targets: ["RubikCore"]),
        .library(name: "RubikSession", targets: ["RubikSession"]),
        .library(name: "RubikPersistence", targets: ["RubikPersistence"]),
    ],
    targets: [
        .target(
            name: "CRubikCore",
            dependencies: ["OpenCV"],
            path: "core",
            exclude: ["CMakeLists.txt", "tests", "tools"],
            sources: ["src"],
            publicHeadersPath: "include",
            linkerSettings: [.linkedLibrary("z")]  // OpenCV core uses the system zlib
        ),
        // OpenCV core + imgproc for the scanner (D-017), static, built from a pinned commit by
        // `make opencv` (scripts/build_opencv.py apple). Not committed: run make opencv first.
        .binaryTarget(name: "OpenCV", path: "deps/opencv/OpenCV.xcframework"),
        .target(
            name: "RubikCore",
            dependencies: ["CRubikCore"],
            path: "ios/RubikCore/Sources/RubikCore"
        ),
        .testTarget(
            name: "RubikCoreTests",
            dependencies: ["RubikCore"],
            path: "ios/RubikCore/Tests/RubikCoreTests"
        ),
        // Session controller (TDD §5.2): pure transition function plus a runner over RubikCore.
        .target(
            name: "RubikSession",
            dependencies: ["RubikCore"],
            path: "ios/RubikSession/Sources/RubikSession"
        ),
        .testTarget(
            name: "RubikSessionTests",
            dependencies: ["RubikSession", "RubikCore"],
            path: "ios/RubikSession/Tests/RubikSessionTests"
        ),
        // Core Data persistence (TDD §9): solve records, the draft, schema versions.
        .target(
            name: "RubikPersistence",
            dependencies: ["RubikSession"],
            path: "ios/RubikPersistence/Sources/RubikPersistence"
        ),
        .testTarget(
            name: "RubikPersistenceTests",
            dependencies: ["RubikPersistence", "RubikSession"],
            path: "ios/RubikPersistence/Tests/RubikPersistenceTests"
        ),
    ],
    cxxLanguageStandard: .cxx17
)
