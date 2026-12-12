import Foundation
import Testing

@testable import RubikSolver

// S3-06: the parts of the camera pipeline that need no camera. The pipeline itself is
// checked on a device by the soak on Settings › Developer › Camera pipeline.

@Test func theGateLetsThroughOneFramePerInterval() {
    var gate = AnalysisGate(interval: 1.0 / 15)
    // 30 fps for one second: every other frame.
    var admitted: [Int] = []
    for frame in 0..<30 where gate.admit(Double(frame) / 30) { admitted.append(frame) }
    #expect(admitted.count == 15)
    #expect(admitted.first == 0)
}

@Test func theGateRestartsWhenTimeGoesBack() {
    var gate = AnalysisGate(interval: 0.1)
    let results = [100.0, 100.05, 3.0, 3.01].map { gate.admit($0) }
    // A restarted session starts its clock earlier: its first frame is analysed at once.
    #expect(results == [true, false, true, false])
}

@Test func statsCountFromSeveralThreads() async {
    let stats = CameraStats()
    await withTaskGroup(of: Void.self) { group in
        for _ in 0..<8 {
            group.addTask {
                for _ in 0..<1000 {
                    stats.update {
                        $0.received += 1
                        $0.inFlight += 1
                        $0.maxInFlight = max($0.maxInFlight, $0.inFlight)
                    }
                    stats.update { $0.inFlight -= 1 }
                }
            }
        }
    }
    let snapshot = stats.snapshot
    #expect(snapshot.received == 8000)
    #expect(snapshot.inFlight == 0)
    #expect((1...8).contains(snapshot.maxInFlight))
    stats.reset()
    #expect(stats.snapshot == CameraStats.Snapshot())
}
