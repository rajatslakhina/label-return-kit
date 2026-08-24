import Foundation

/// Which decision rule was in force when a request was admitted.
///
/// A label that comes back after the gate has moved does not label the gate that is running now. It
/// is evidence about a rule that no longer exists, and folding it into the current estimate is the
/// quietest way to certify a threshold nothing was ever measured against. The fingerprint is carried
/// on the admission and repeated on the label so the mismatch is a rejection rather than a silent
/// merge.
///
/// The threshold is rounded to a fixed number of places on the way in, because a rule is not
/// different for being a floating-point ulp away from itself.
public struct GateFingerprint: Sendable, Hashable, CustomStringConvertible {
    public let identifier: String
    public let threshold: Double

    public init(identifier: String, threshold: Double) {
        self.identifier = identifier
        self.threshold = (threshold * 10_000).rounded() / 10_000
    }

    public var description: String {
        "\(identifier)@\(Formatting.number(threshold, places: 4))"
    }
}
