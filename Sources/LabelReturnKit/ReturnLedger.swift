import Foundation

/// The record of what was admitted and what has come back for it.
///
/// An actor because the two sides run on different clocks and neither may block the other: requests
/// are admitted in the serving path, and verified outcomes arrive later, out of order, from
/// somewhere else entirely. What the actor guarantees is that a label is only ever matched against
/// an admission that was already on file, which is the property every rejection arm depends on.
///
/// The ledger accepts admissions up front rather than incrementally. A ledger that grew while it was
/// being audited would make ``snapshot(asOf:)`` a moving target and the wait curve meaningless.
public actor ReturnLedger {
    private let admissions: [PendingAdmission]
    private let byID: [String: PendingAdmission]
    private var labels: [String: ReturnedLabel] = [:]
    private var rejections: [ReturnRejection] = []

    public init(admissions: [PendingAdmission]) throws {
        var index: [String: PendingAdmission] = [:]
        for admission in admissions {
            guard admission.admissionProbability > 0, admission.admissionProbability <= 1 else {
                throw LabelReturnError.invalidAdmissionProbability(
                    id: admission.id,
                    probability: admission.admissionProbability
                )
            }
            guard index.updateValue(admission, forKey: admission.id) == nil else {
                throw LabelReturnError.duplicateAdmission(admission.id)
            }
        }
        self.admissions = admissions
        self.byID = index
    }

    /// Offer one returning label. Nothing is overwritten and nothing is invented; a label the ledger
    /// cannot place is kept as a rejection so the count of what was thrown away is auditable.
    @discardableResult
    public func record(_ label: ReturnedLabel) -> RecordOutcome {
        guard let admission = byID[label.id] else {
            return reject(.unmatched(label.id))
        }
        if let existing = labels[label.id] {
            return reject(.duplicate(id: label.id, existing: existing.outcome, arriving: label.outcome))
        }
        guard admission.gate == label.gate else {
            return reject(.staleGate(id: label.id, admitted: admission.gate, returned: label.gate))
        }
        guard label.returnedAt > admission.admittedAt else {
            return reject(
                .notAfterAdmission(
                    id: label.id,
                    admittedAt: admission.admittedAt,
                    returnedAt: label.returnedAt
                )
            )
        }
        labels[label.id] = label
        return .accepted
    }

    /// Offer many labels in arrival order, returning one outcome per label.
    @discardableResult
    public func record(contentsOf labels: [ReturnedLabel]) -> [RecordOutcome] {
        labels.map { record($0) }
    }

    /// Every label the ledger declined, in the order it declined them.
    public var declined: [ReturnRejection] {
        rejections
    }

    /// The ledger as it stood at `asOf`: admissions made by then, and among them the labels that had
    /// come back by then.
    public func snapshot(asOf: LogicalTime) -> LedgerSnapshot {
        var returned: [ReturnRecord] = []
        var pending: [PendingAdmission] = []
        for admission in admissions where admission.admittedAt <= asOf {
            if let label = labels[admission.id], label.returnedAt <= asOf {
                returned.append(
                    ReturnRecord(admission: admission, outcome: label.outcome, returnedAt: label.returnedAt)
                )
            } else {
                pending.append(admission)
            }
        }
        return LedgerSnapshot(asOf: asOf, returned: returned, pending: pending)
    }

    /// The last tick at which anything happened — the earliest cutoff past which the picture stops
    /// changing, and therefore the only honest end point for a wait curve.
    public var horizon: LogicalTime {
        let admitted = admissions.map { $0.admittedAt.tick }
        let returned = labels.values.map { $0.returnedAt.tick }
        return LogicalTime((admitted + returned).max() ?? 0)
    }

    private func reject(_ rejection: ReturnRejection) -> RecordOutcome {
        rejections.append(rejection)
        return .rejected(rejection)
    }
}
