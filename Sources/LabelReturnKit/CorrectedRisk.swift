import Foundation

/// What the population loss rate can be, given labels that have come back and labels that have not.
///
/// The single most useful thing in this type is that ``lower`` is not a conservative construction —
/// it is exactly the number a system produces by closing its books and counting the labels it has.
/// Treating an unreturned label as a clean one is not a modelling choice anybody makes on purpose;
/// it is what happens when the outstanding column is left out of the arithmetic. Naming it as the
/// floor of the interval, rather than as a separate "naive" figure sitting alongside, is the whole
/// argument: **the number you get by not waiting is the most optimistic number your evidence
/// allows.**
public struct CorrectedRisk: Sendable, Hashable {
    /// Every outstanding label comes back clean. Identical to closing the books now.
    public let lower: Double

    /// Every outstanding label comes back a loss.
    public let upper: Double

    /// The reweighted rate over returned labels only, `nil` when the diagnosis does not support one.
    /// Valid only if what is missing is missing at random, which is an assumption about the
    /// verification pipeline and not a property of this data.
    public let pointEstimate: Double?

    /// Kish effective sample size over the returned weights. Small numbers here mean one heavily
    /// weighted observation is carrying the estimate, whatever the raw count says.
    public let effectiveSampleSize: Double

    public let totalWeight: Double
    public let pendingWeight: Double
    public let diagnosis: ReturnDiagnosis

    public var width: Double {
        upper - lower
    }

    /// The share of the population this reading has no evidence about at all.
    public var unobservedShare: Double {
        pendingWeight / totalWeight
    }

    public var summary: String {
        let interval = "[\(Formatting.number(lower, places: 4)), \(Formatting.number(upper, places: 4))]"
        let point = pointEstimate.map { Formatting.number($0, places: 4) } ?? "withheld"
        return "\(interval) width \(Formatting.number(width, places: 4)), point \(point), "
            + "ESS \(Formatting.number(effectiveSampleSize, places: 2))"
    }

    /// Read a snapshot. Returns `nil` when there is nothing admitted to read, rather than an interval
    /// of zero width around zero that would pass any budget put to it.
    public static func estimate(from snapshot: LedgerSnapshot, selectivityTolerance: Double) -> CorrectedRisk? {
        let diagnosis = ReturnDiagnosis.diagnose(snapshot, tolerance: selectivityTolerance)
        guard diagnosis != .noAdmissions else {
            return nil
        }
        let total = snapshot.totalWeight
        let pending = snapshot.pendingWeight
        let loss = snapshot.returnedLossWeight
        let returned = snapshot.returnedWeight
        let point: Double?
        if diagnosis.supportsPointEstimate, returned > 0 {
            point = loss / returned
        } else {
            point = nil
        }
        return CorrectedRisk(
            lower: loss / total,
            upper: (loss + pending) / total,
            pointEstimate: point,
            effectiveSampleSize: kishSize(of: snapshot.returned.map { $0.admission.weight }),
            totalWeight: total,
            pendingWeight: pending,
            diagnosis: diagnosis
        )
    }

    /// `(Σw)² / Σw²` — the count of equally weighted observations that would carry as much
    /// information as these unequally weighted ones.
    static func kishSize(of weights: [Double]) -> Double {
        let sum = weights.reduce(0, +)
        let squares = weights.reduce(0) { $0 + $1 * $1 }
        guard squares > 0 else {
            return 0
        }
        return sum * sum / squares
    }
}
