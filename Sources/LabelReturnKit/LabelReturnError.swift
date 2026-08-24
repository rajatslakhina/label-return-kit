import Foundation

/// Refusals to build a ledger at all. Each one is a fact about the input that no later arithmetic
/// could recover from, so it is caught at construction rather than propagated as a nan.
public enum LabelReturnError: Error, Sendable, Hashable, CustomStringConvertible {
    /// Two admissions sharing an id. The ledger matches returning labels by id, so a duplicate makes
    /// every later match ambiguous.
    case duplicateAdmission(String)

    /// An admission probability outside `(0, 1]`. Zero is the specific one that matters: a request
    /// that had no chance of being admitted cannot be reweighted, which is the whole reason a
    /// deterministic gate is not correctable.
    case invalidAdmissionProbability(id: String, probability: Double)

    public var description: String {
        switch self {
        case .duplicateAdmission(let id):
            return "duplicate admission id \(id)"
        case .invalidAdmissionProbability(let id, let probability):
            return "admission \(id) has probability \(Formatting.number(probability, places: 4)), "
                + "which is outside (0, 1]"
        }
    }
}
