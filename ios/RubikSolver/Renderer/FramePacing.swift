import Foundation

/// Summary of frame intervals recorded during a scripted playback (TDD §10.1: "≥95% of frames
/// within the display's frame budget during turns at 60 Hz on baseline devices").
struct FramePacingReport: Equatable {
    let frames: Int
    let budgetMilliseconds: Double
    let p50Milliseconds: Double
    let p95Milliseconds: Double
    let maxMilliseconds: Double
    /// Frames whose interval was at most 1.5× the budget, i.e. no vsync interval was missed.
    let withinBudgetFraction: Double
    let droppedFrames: Int

    /// The TDD target: at least 95% of frames within budget.
    var meetsTarget: Bool { withinBudgetFraction >= 0.95 }

    init?(intervals: [TimeInterval], budget: TimeInterval = 1.0 / 60.0) {
        // The first interval after a pause measures the pause, not rendering.
        let samples = Array(intervals.dropFirst()).sorted()
        guard !samples.isEmpty else { return nil }
        func percentile(_ p: Double) -> Double {
            samples[min(samples.count - 1, Int((p * Double(samples.count - 1)).rounded()))] * 1000
        }
        let late = samples.filter { $0 > budget * 1.5 }
        frames = samples.count
        budgetMilliseconds = budget * 1000
        p50Milliseconds = percentile(0.5)
        p95Milliseconds = percentile(0.95)
        maxMilliseconds = samples.last! * 1000
        withinBudgetFraction = Double(samples.count - late.count) / Double(samples.count)
        droppedFrames = late.reduce(0) { $0 + max(1, Int(($1 / budget).rounded()) - 1) }
    }

    /// The frame budget for a screen. The target is 60 Hz (TDD §10.1); a faster screen
    /// (ProMotion, 120 Hz) still gets the 60 Hz budget, since the app doesn't ask for more and
    /// iOS caps it at 60 frames a second, so every frame would count as late against 1/120 s.
    static func budget(maximumFramesPerSecond: Int?) -> TimeInterval {
        1.0 / Double(min(maximumFramesPerSecond ?? 60, 60))
    }

    var summary: String {
        String(format: "%d frames, %.1f%% within %.1f ms, p50 %.1f ms, p95 %.1f ms, max %.1f ms, %d dropped",
               frames, withinBudgetFraction * 100, budgetMilliseconds, p50Milliseconds,
               p95Milliseconds, maxMilliseconds, droppedFrames)
    }
}
