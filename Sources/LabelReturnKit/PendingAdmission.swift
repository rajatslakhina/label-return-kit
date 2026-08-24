import Foundation

/// A request that was answered and whose outcome has not been verified yet.
///
/// Everything the audit needs is fixed at admission time. The admission probability is what makes
/// the observation reweightable, the region is what makes the return process checkable, and the
/// fingerprint is what makes a late label refusable. None of the three can be reconstructed once the
/// label arrives, which is why they are recorded before there is anything to record them about.
public struct PendingAdmission: Sendable, Hashable, Identifiable {
    public let id: String
    public let region: RegionKey
    public let admissionProbability: Double
    public let admittedAt: LogicalTime
    public let gate: GateFingerprint

    public init(
        id: String,
        region: RegionKey,
        admissionProbability: Double,
        admittedAt: LogicalTime,
        gate: GateFingerprint
    ) {
        self.id = id
        self.region = region
        self.admissionProbability = admissionProbability
        self.admittedAt = admittedAt
        self.gate = gate
    }

    /// How many population members this one observation stands for.
    ///
    /// A request admitted at certainty speaks only for itself. One admitted at `0.2` speaks for five,
    /// and if it never returns a label the hole it leaves is five times the size.
    public var weight: Double {
        1 / admissionProbability
    }
}
