import Foundation

/// What a verified outcome turned out to be.
///
/// Deliberately two-valued. A partial credit scale would let a caller express uncertainty about an
/// outcome in the same field the package uses to express uncertainty about *whether there is* an
/// outcome, and those two are the exact pair this package exists to keep apart.
public enum LabelOutcome: Sendable, Hashable, CustomStringConvertible {
    case loss
    case noLoss

    public var lossValue: Double {
        switch self {
        case .loss: return 1
        case .noLoss: return 0
        }
    }

    public var description: String {
        switch self {
        case .loss: return "loss"
        case .noLoss: return "no loss"
        }
    }
}

/// A verified outcome arriving for a request that was admitted earlier.
public struct ReturnedLabel: Sendable, Hashable, Identifiable {
    public let id: String
    public let outcome: LabelOutcome
    public let returnedAt: LogicalTime

    /// The gate the verifier believes it is labelling. Repeated here rather than looked up, so a
    /// label produced against a stale copy of the rule announces itself instead of matching by id
    /// and being folded in.
    public let gate: GateFingerprint

    public init(id: String, outcome: LabelOutcome, returnedAt: LogicalTime, gate: GateFingerprint) {
        self.id = id
        self.outcome = outcome
        self.returnedAt = returnedAt
        self.gate = gate
    }
}
