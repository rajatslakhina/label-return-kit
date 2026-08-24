import Foundation

/// What the return process itself looks like, judged before any risk figure is quoted.
///
/// The order of the arms is the order of the questions, and it matters. Whether anything was
/// admitted comes first, because an empty ledger satisfies every budget anybody could ask for.
/// Whether everything came back comes next, because a complete ledger needs no correction at all.
/// Only then is it worth asking whether what is missing is missing evenly — a question that has no
/// meaning once there is nothing missing.
public enum ReturnDiagnosis: Sendable, Hashable, CustomStringConvertible {
    /// Nothing to audit. Reported rather than answered, because "no evidence" arriving as "risk of
    /// zero" is the exact shape of failure this package exists to catch.
    case noAdmissions

    /// Every admission has a label. The correction is the identity and the bracket has zero width.
    case complete

    /// Labels are outstanding, and the regions disagree about how many. The point estimate is
    /// withheld: reweighting the returned labels assumes what is missing is missing at random, and
    /// this is the observable half of that assumption failing.
    case selectiveByRegion(worst: RegionKey, returnRate: Double, pooled: Double)

    /// Labels are outstanding and no region is conspicuously behind. The point estimate is offered,
    /// still resting on an assumption no arithmetic here can check.
    case incomplete(pendingFraction: Double)

    /// Whether a point estimate may be quoted at all under this diagnosis.
    public var supportsPointEstimate: Bool {
        switch self {
        case .noAdmissions, .selectiveByRegion:
            return false
        case .complete, .incomplete:
            return true
        }
    }

    public var description: String {
        switch self {
        case .noAdmissions:
            return "no admissions — nothing to correct"
        case .complete:
            return "complete — every admission labelled"
        case .selectiveByRegion(let worst, let returnRate, let pooled):
            return "selective — \(worst) returns \(Formatting.percent(returnRate)) against "
                + "\(Formatting.percent(pooled)) pooled"
        case .incomplete(let pendingFraction):
            return "incomplete — \(Formatting.percent(pendingFraction)) of admissions outstanding"
        }
    }

    /// Judge a snapshot's return process.
    ///
    /// `tolerance` is how far one region's return rate may sit from the pooled rate before the
    /// process is called selective, in absolute share. The worst offender is reported rather than a
    /// list, because the caller's next move is the same whichever region it is.
    public static func diagnose(_ snapshot: LedgerSnapshot, tolerance: Double) -> ReturnDiagnosis {
        guard let pooled = snapshot.returnRate else {
            return .noAdmissions
        }
        guard !snapshot.pending.isEmpty else {
            return .complete
        }
        if let offender = worstOffender(snapshot, pooled: pooled, tolerance: tolerance) {
            return .selectiveByRegion(worst: offender.region, returnRate: offender.rate, pooled: pooled)
        }
        return .incomplete(pendingFraction: Double(snapshot.pending.count) / Double(snapshot.admissionCount))
    }

    /// The region furthest from the pooled rate, and only if it is further than the tolerance allows.
    ///
    /// Written to return `nil` for "nobody is out of line" rather than for "there were no regions".
    /// The second case cannot happen here — ``diagnose(_:tolerance:)`` has already established that
    /// the snapshot holds admissions, and an admission carries a region — and an optional whose empty
    /// arm is unreachable is one a coverage report will happily call exercised.
    static func worstOffender(
        _ snapshot: LedgerSnapshot,
        pooled: Double,
        tolerance: Double
    ) -> (region: RegionKey, rate: Double)? {
        snapshot.regions
            .compactMap { region in snapshot.returnRate(in: region).map { (region: region, rate: $0) } }
            .filter { abs($0.rate - pooled) > tolerance }
            .max { abs($0.rate - pooled) < abs($1.rate - pooled) }
    }
}
