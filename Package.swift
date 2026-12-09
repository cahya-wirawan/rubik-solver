// swift-tools-version:5.9
//
// Swift package that compiles the C++ core and wraps its C interface for the iOS app
// (Implementation Plan §4.4). The package lives at the repository root because SwiftPM
// target paths must be inside the package directory, and the core sources stay in core/
// where CMake also builds them.
import PackageDescription

let package = Package(
    name: "RubikCore",
    platforms: [.iOS("26.0"), .macOS(.v13)],
    products: [
        .library(name: "RubikCore", targets: ["RubikCore"]),
    ],
    targets: [
        .target(
            name: "CRubikCore",
            path: "core",
            exclude: ["CMakeLists.txt", "tests", "tools"],
            sources: ["src"],
            publicHeadersPath: "include"
        ),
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
    ],
    cxxLanguageStandard: .cxx17
)
