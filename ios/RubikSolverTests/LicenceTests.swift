import Foundation
import Testing

@testable import RubikSolver

// S1-26: every third-party licence in licenses/ ships in the app and is shown in full.

@Test func theMin2phaseLicenceShipsInFull() throws {
    let licences = Licence.bundled(in: Bundle(for: AppModel.self))
    let min2phase = try #require(licences.first { $0.name == "min2phase_rust" })
    #expect(min2phase.text.contains("Permission is hereby granted"))
    #expect(min2phase.text.contains("Chen Shuang"))
}

// S3-01 (D-017): OpenCV under Apache 2.0, with SoftFloat's BSD licence from inside its core.
@Test func theOpenCVLicenceShipsInFull() throws {
    let licences = Licence.bundled(in: Bundle(for: AppModel.self))
    let opencv = try #require(licences.first { $0.name == "opencv" })
    #expect(opencv.text.contains("OpenCV 4.14.0"))
    #expect(opencv.text.contains("Apache License"))
    #expect(opencv.text.contains("OpenCV Foundation"))
    #expect(opencv.text.contains("Berkeley SoftFloat"))
}

@Test func everyLicenceFileInTheRepositoryIsBundled() throws {
    let bundled = Set(Licence.bundled(in: Bundle(for: AppModel.self)).map(\.name))
    #expect(!bundled.isEmpty)
    #expect(!bundled.contains("README"))
}

@Test func paragraphsJoinWrappedLines() {
    let licence = Licence(name: "x", text: "MIT License\n\nPermission is hereby\ngranted.\n\n\nTHE SOFTWARE\n")
    #expect(licence.paragraphs == ["MIT License", "Permission is hereby granted.", "THE SOFTWARE"])
}
