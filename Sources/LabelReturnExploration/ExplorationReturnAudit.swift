import Foundation
import ExplorationChannelKit
import LabelReturnKit

/// The three things a channel's ledger does not record, gathered in one place.
///
/// They travel together because they are useless apart: a fingerprint with no bands cannot see a
/// selective return process, and bands with no fingerprint cannot see a label for a rule that has
/// been replaced. Gathering them also keeps the audit entry points down to a readable arity, which
/// is the difference between a bridge somebody uses and one they reimplement.
public struct ExplorationAuditPlan: Sendable {
    /// Ascending upper edges for the depth bands.
    public let edges: [Double]

    /// The continuous loss above which a channel's observation counts as a loss.
    public let lossThreshold: Double

    /// The rule the channel was enforcing when it admitted this traffic.
    public let gate: GateFingerprint

    public init(edges: [Double], lossThreshold: Double, gate: GateFingerprint) {
        self.edges = edges
        self.lossThreshold = lossThreshold
        self.gate = gate
    }
}

/// Reads a channel's ledger as a return audit.
///
/// ``ExplorationChannelKit/ExplorationLedger`` already knows which admissions are outstanding — it
/// calls them "spend that bought nothing" — but it has no way to say what their absence does to a
/// number computed from the rest. Nothing in it carries a clock, so a label that arrived after the
/// threshold moved is indistinguishable from one that arrived immediately; and nothing in it carries
/// a region, so a return process that has brought back every shallow label and no deep one reports
/// the same single rate as one running evenly.
///
/// This bridge supplies the three things the channel does not have — a tick, a fingerprint, and a
/// band — and hands the result to the estimators, so the channel's own spend can be audited on the
/// terms it was bought under.
public enum ExplorationReturnAudit: Sendable {
    /// Convert a channel's entries into admissions, banded by depth.
    ///
    /// `admittedAt` is supplied by the caller because the channel does not record it. A caller with
    /// no clock at all can pass a constant: the audit still bands and still brackets, it simply
    /// cannot produce a wait curve, which is the honest consequence of not having timed anything.
    public static func admissions(
        from entries: [ExplorationEntry],
        plan: ExplorationAuditPlan,
        admittedAt: (ExplorationEntry) -> LogicalTime
    ) -> [PendingAdmission] {
        entries.map { entry in
            PendingAdmission(
                id: entry.id,
                region: DepthBanding.band(forDepth: entry.depth, edges: plan.edges),
                admissionProbability: entry.admissionProbability,
                admittedAt: admittedAt(entry),
                gate: plan.gate
            )
        }
    }

    /// Convert the labels a channel has already attached into returning labels.
    ///
    /// The channel records loss as a continuous value; this package records it as one of two things.
    /// The collapse is deliberate and it happens here, at the boundary, rather than inside a type
    /// that would then be carrying a caller's uncertainty *about an outcome* in the same field it
    /// uses for uncertainty about *whether there is one*. Those two are the pair the whole audit
    /// depends on keeping apart.
    public static func labels(
        from entries: [ExplorationEntry],
        plan: ExplorationAuditPlan,
        returnedAt: (ExplorationEntry) -> LogicalTime
    ) -> [ReturnedLabel] {
        entries.compactMap { entry in
            guard let loss = entry.observedLoss else {
                return nil
            }
            return ReturnedLabel(
                id: entry.id,
                outcome: loss > plan.lossThreshold ? .loss : .noLoss,
                returnedAt: returnedAt(entry),
                gate: plan.gate
            )
        }
    }

    /// Build a ledger from a channel's entries and feed it every label the channel already holds.
    ///
    /// Returns the ledger and the outcome of each offered label, so a caller can see what the audit
    /// refused to take rather than discovering later that a count does not add up.
    public static func ledger(
        from entries: [ExplorationEntry],
        plan: ExplorationAuditPlan,
        admittedAt: (ExplorationEntry) -> LogicalTime,
        returnedAt: (ExplorationEntry) -> LogicalTime
    ) async throws -> (ledger: ReturnLedger, outcomes: [RecordOutcome]) {
        let ledger = try ReturnLedger(
            admissions: admissions(from: entries, plan: plan, admittedAt: admittedAt)
        )
        let offered = labels(from: entries, plan: plan, returnedAt: returnedAt)
        let outcomes = await ledger.record(contentsOf: offered)
        return (ledger, outcomes)
    }
}
