import Foundation

/// One admission and the outcome that came back for it.
public struct ReturnRecord: Sendable, Hashable, Identifiable {
    public let admission: PendingAdmission
    public let outcome: LabelOutcome
    public let returnedAt: LogicalTime

    public init(admission: PendingAdmission, outcome: LabelOutcome, returnedAt: LogicalTime) {
        self.admission = admission
        self.outcome = outcome
        self.returnedAt = returnedAt
    }

    public var id: String {
        admission.id
    }

    /// How long this label took to come back. The number that decides everything downstream: it is
    /// the reason a cutoff is a choice rather than a formality.
    public var delay: Int {
        returnedAt.tick - admission.admittedAt.tick
    }
}

/// The ledger as it stood at one moment, with nothing in it that had not happened yet.
///
/// Taken *as of* a tick rather than read live, because the whole question this package answers is
/// what a figure would have been if you had stopped waiting at a particular point. A snapshot that
/// silently included a label from the future would make the wait curve flat and the finding
/// invisible.
public struct LedgerSnapshot: Sendable, Hashable {
    public let asOf: LogicalTime
    public let returned: [ReturnRecord]
    public let pending: [PendingAdmission]

    public init(asOf: LogicalTime, returned: [ReturnRecord], pending: [PendingAdmission]) {
        self.asOf = asOf
        self.returned = returned
        self.pending = pending
    }

    public var admissionCount: Int {
        returned.count + pending.count
    }

    /// Population weight carried by labels that came back.
    public var returnedWeight: Double {
        returned.reduce(0) { $0 + $1.admission.weight }
    }

    /// Population weight carried by admissions still outstanding — the size of the hole, measured in
    /// the same units as the answer.
    public var pendingWeight: Double {
        pending.reduce(0) { $0 + $1.weight }
    }

    public var totalWeight: Double {
        returnedWeight + pendingWeight
    }

    /// Weight of returned labels that turned out to be losses.
    public var returnedLossWeight: Double {
        returned.reduce(0) { $0 + ($1.outcome == .loss ? $1.admission.weight : 0) }
    }

    /// Distinct regions present, in first-admission order, so a report over them is stable.
    public var regions: [RegionKey] {
        var seen: Set<RegionKey> = []
        var ordered: [RegionKey] = []
        for region in returned.map({ $0.admission.region }) + pending.map({ $0.region })
        where seen.insert(region).inserted {
            ordered.append(region)
        }
        return ordered
    }

    /// The share of one region's admissions whose labels have come back.
    public func returnRate(in region: RegionKey) -> Double? {
        let returnedHere = returned.filter { $0.admission.region == region }.count
        let pendingHere = pending.filter { $0.region == region }.count
        let total = returnedHere + pendingHere
        guard total > 0 else {
            return nil
        }
        return Double(returnedHere) / Double(total)
    }

    /// The pooled return rate across every region.
    public var returnRate: Double? {
        guard admissionCount > 0 else {
            return nil
        }
        return Double(returned.count) / Double(admissionCount)
    }
}
