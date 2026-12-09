import Foundation

/// Seconds to cut from the start and end of several files at once.
struct BatchTrimCuts: Equatable {
    var startCut: TimeInterval = 0
    var endCut: TimeInterval = 0

    var isEmpty: Bool {
        startCut <= 0 && endCut <= 0
    }

    /// The range kept in a file of `duration` seconds, or nil if the file is too short for these cuts.
    func range(forDuration duration: TimeInterval) -> ClosedRange<TimeInterval>? {
        let start = max(0, startCut)
        let end = duration - max(0, endCut)
        guard end - start >= MediaTrimmer.minimumLength else { return nil }
        return start...end
    }
}
