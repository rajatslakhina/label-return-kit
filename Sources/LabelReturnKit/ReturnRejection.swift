import Foundation

/// Why a returning label was not accepted.
///
/// Every arm is a label that a ledger matching purely on id would have taken. They are separated
/// because they mean different things about the system that produced them: an unmatched label is a
/// bookkeeping fault upstream, a duplicate is a retry, a stale one is a verifier running behind a
/// deploy, and one dated before its own admission is a clock that ran backwards. Collapsing them
/// into a single boolean would leave the operator with a count and no cause.
public enum ReturnRejection: Sendable, Hashable, CustomStringConvertible {
    /// A label for a request this ledger never admitted. Somebody else's evidence.
    case unmatched(String)

    /// A second label for a request already labelled. The first one stands; a verifier that changes
    /// its mind needs to say so somewhere the audit can see it, not by overwriting.
    case duplicate(id: String, existing: LabelOutcome, arriving: LabelOutcome)

    /// The label names a different decision rule than the admission did.
    case staleGate(id: String, admitted: GateFingerprint, returned: GateFingerprint)

    /// The label is dated at or before the admission it labels. An outcome cannot be verified before
    /// the request that produced it was answered, and a label sharing its admission's tick has not
    /// waited for anything — both are a clock fault rather than a fast verifier.
    case notAfterAdmission(id: String, admittedAt: LogicalTime, returnedAt: LogicalTime)

    public var id: String {
        switch self {
        case .unmatched(let id): return id
        case .duplicate(let id, _, _): return id
        case .staleGate(let id, _, _): return id
        case .notAfterAdmission(let id, _, _): return id
        }
    }

    public var description: String {
        switch self {
        case .unmatched(let id):
            return "\(id): no admission on file"
        case .duplicate(let id, let existing, let arriving):
            return "\(id): already labelled \(existing), arriving \(arriving)"
        case .staleGate(let id, let admitted, let returned):
            return "\(id): admitted under \(admitted), label claims \(returned)"
        case .notAfterAdmission(let id, let admittedAt, let returnedAt):
            return "\(id): returned \(returnedAt), admitted \(admittedAt) — not after"
        }
    }
}

/// The outcome of offering one label to the ledger.
public enum RecordOutcome: Sendable, Hashable, CustomStringConvertible {
    case accepted
    case rejected(ReturnRejection)

    public var wasAccepted: Bool {
        if case .accepted = self { return true }
        return false
    }

    public var rejection: ReturnRejection? {
        if case .rejected(let rejection) = self { return rejection }
        return nil
    }

    public var description: String {
        switch self {
        case .accepted: return "accepted"
        case .rejected(let rejection): return "rejected — \(rejection)"
        }
    }
}
