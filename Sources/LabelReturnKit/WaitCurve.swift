import Foundation

/// The same ledger read at a series of cutoffs, so that a risk figure can be seen for what it is: a
/// function of how long somebody waited.
///
/// A single reading cannot show this. Quoted alone, a loss rate looks like a property of the system;
/// swept across cutoffs it is visibly a property of the *report*, climbing as the slow labels land.
/// The sweep is also the only cheap way to catch an estimator that has stopped depending on its
/// input — a curve that never moves is not a stable measurement, it is a disconnected one.
public enum WaitCurve {
    /// One cutoff and what the audit would have said there.
    public struct Row: Sendable, Hashable {
        public let cutoff: LogicalTime
        public let returned: Int
        public let pending: Int
        public let risk: CorrectedRisk?
        public let verdict: ReauditVerdict?

        public init(
            cutoff: LogicalTime,
            returned: Int,
            pending: Int,
            risk: CorrectedRisk?,
            verdict: ReauditVerdict?
        ) {
            self.cutoff = cutoff
            self.returned = returned
            self.pending = pending
            self.risk = risk
            self.verdict = verdict
        }
    }

    /// Read the ledger at every cutoff given, in the order given.
    public static func build(
        ledger: ReturnLedger,
        cutoffs: [LogicalTime],
        alpha: Double,
        selectivityTolerance: Double
    ) async -> [Row] {
        var rows: [Row] = []
        for cutoff in cutoffs {
            let snapshot = await ledger.snapshot(asOf: cutoff)
            let risk = CorrectedRisk.estimate(from: snapshot, selectivityTolerance: selectivityTolerance)
            rows.append(
                Row(
                    cutoff: cutoff,
                    returned: snapshot.returned.count,
                    pending: snapshot.pending.count,
                    risk: risk,
                    verdict: risk.map { ReauditVerdict.reaudit($0, alpha: alpha) }
                )
            )
        }
        return rows
    }

    /// The first cutoff at which the audit stops saying "not yet", or `nil` if it never does.
    ///
    /// This is the number worth putting in front of somebody deciding how long to wait, and it is
    /// frequently much later than the point at which the *point estimate* looks stable — which is
    /// the trap, because the point estimate stops moving long before the interval closes.
    public static func firstSettled(in rows: [Row]) -> Row? {
        rows.first { $0.verdict?.isSettled == true }
    }

    /// Whether the bracket narrows monotonically across these rows.
    ///
    /// It does exactly when no new admissions arrive during the sweep: each returning label moves
    /// the floor up or the ceiling down and never the reverse. A `false` here is not a bug — it is
    /// the system still admitting traffic, and it means the interval is chasing a population that
    /// keeps growing. **A channel that never stops exploring never converges**, and this is where
    /// that shows up.
    public static func narrowsMonotonically(_ rows: [Row]) -> Bool {
        var previous: CorrectedRisk?
        for row in rows {
            guard let current = row.risk else {
                continue
            }
            if let previous, current.lower < previous.lower || current.upper > previous.upper {
                return false
            }
            previous = current
        }
        return true
    }
}
