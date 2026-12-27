import CoreGraphics

/// Where a scroll gesture is in its life, like a trackpad reports it.
enum DozbitScrollPhase: Equatable, Sendable {
    /// A finger landed on Dozbit. Stop any coasting you are doing yourself.
    case began
    /// The finger is rolling Dozbit. Apply the delta 1:1.
    case changed
    /// The finger left. If `coasting`, `.momentum` deltas follow until `.momentumEnded`.
    case ended(coasting: Bool)
    /// Dozbit is rolling on its own after a flick.
    case momentum
    /// The coast ran out, or Dozbit was caught.
    case momentumEnded
}

/// Something Dozbit can scroll.
///
/// `delta` is how far the content should move, in points, with y pointing
/// down: the page follows the ball's surface the way it follows a finger.
/// `.began`, `.ended` and `.momentumEnded` carry a zero delta.
@MainActor
protocol DozbitScrollTarget: AnyObject {
    func dozbitScroll(_ delta: CGVector, phase: DozbitScrollPhase)
}
