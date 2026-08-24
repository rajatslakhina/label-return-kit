import Foundation
import ExplorationChannelKit
import LabelReturnExploration
import LabelReturnKit

@main
enum LabelReturnDemo {
    static let alpha = 0.15
    static let tolerance = 0.15

    static func main() async throws {
        header("LabelReturnKit — what a risk figure looks like before the slow labels land")
        try await partA()
        try await partB()
        try await partC()
        try await partD()
    }

    // MARK: - A

    static func partA() async throws {
        header("A. Four labels the ledger will not take")

        let (admissions, _) = Fixtures.settledPopulation()
        let ledger = try ReturnLedger(admissions: admissions)

        let good = ReturnedLabel(id: "p0", outcome: .noLoss, returnedAt: LogicalTime(3), gate: Fixtures.gate)
        let offers: [(String, ReturnedLabel)] = [
            ("a label for a request nobody admitted",
             ReturnedLabel(id: "x9", outcome: .loss, returnedAt: LogicalTime(4), gate: Fixtures.gate)),
            ("a second label for p0",
             ReturnedLabel(id: "p0", outcome: .loss, returnedAt: LogicalTime(7), gate: Fixtures.gate)),
            ("a label produced against the threshold after it moved",
             ReturnedLabel(id: "p1", outcome: .loss, returnedAt: LogicalTime(6), gate: Fixtures.movedGate)),
            ("a label dated at the same tick as the request it labels",
             ReturnedLabel(id: "p2", outcome: .noLoss, returnedAt: LogicalTime(0), gate: Fixtures.gate))
        ]

        print("  accepted first: p0 no loss at t3 -> \(await ledger.record(good))")
        for (why, label) in offers {
            print("  \(why)")
            print("    -> \(await ledger.record(label))")
        }
        let declined = await ledger.declined
        print("  declined \(declined.count) of 5 offered; one accepted")
        print("""
          Each arm means something different about the system upstream, which is why a boolean here
          would be useless: a retry, a bookkeeping fault, a verifier running behind a deploy, and a
          clock that ran backwards all need different people to look at them.
        """)
    }

    // MARK: - B

    static func partB() async throws {
        header("B. The same population, read at eight different cutoffs")

        let (admissions, labels) = Fixtures.settledPopulation()
        let ledger = try ReturnLedger(admissions: admissions)
        await ledger.record(contentsOf: labels)

        let cutoffs = [1, 2, 3, 4, 6, 9, 10, 12].map(LogicalTime.init)
        let rows = await WaitCurve.build(
            ledger: ledger,
            cutoffs: cutoffs,
            alpha: alpha,
            selectivityTolerance: tolerance
        )
        printCurve(rows)

        commentaryB(rows)
    }

    static func commentaryB(_ rows: [WaitCurve.Row]) {
        guard let last = rows.last?.risk, let first = rows.first?.risk else {
            fatalError("the sweep produced no readings")
        }
        print("""
          The floor moved from \(fixed(first.lower)) to \(fixed(last.lower)) and nothing about the
          system changed in between. That floor is not a conservative construction — it is exactly
          the number produced by counting the labels you have and closing the books. A team quoting
          it at t\(rows[0].cutoff.tick) reports \(fixed(first.lower)) against a truth of \(fixed(last.lower)),
          and it is still reporting \(fixed(rows[4].risk?.lower)) at t\(rows[4].cutoff.tick) with 26 of 32 labels in.
        """)
        print("""
          The point estimate is not the safer number. At t2 it reads \(pointText(rows[1].risk)) on ten
          returned labels, offered rather than withheld — the return process passes the selectivity
          check because both regions are equally behind. **The selectivity here is by outcome, and
          outcome is the one thing you cannot stratify on**: you would need the labels you are
          missing in order to notice they are missing. Losses take nine ticks or more in this
          population and clean answers two to four, so every early reading is drawn entirely from
          the flattering half.
        """)
        print("""
          The diagnosis column flickers — offered at t2, withheld at t3, t4 and t6, offered again at t9 —
          and that is a real limit rather than a rendering artefact. The explored region holds eight
          admissions, so its return rate moves in steps of 12.5% and crosses the 15% tolerance
          repeatedly as labels land. **Whether a point estimate is available is itself a function of
          when you looked.** On regions this small the check is a smoke alarm, not a measurement.
        """)
        let settled = WaitCurve.firstSettled(in: rows)
        print("  first cutoff at which the audit settles: "
            + (settled.map { "t\($0.cutoff.tick) — \(verdictText($0.verdict))" } ?? "never"))
        print("  bracket narrows monotonically: \(WaitCurve.narrowsMonotonically(rows))")
    }

    // MARK: - C

    static func partC() async throws {
        header("C. The same audit while the channel is still admitting")

        let (admissions, labels) = Fixtures.openPopulation()
        let ledger = try ReturnLedger(admissions: admissions)
        await ledger.record(contentsOf: labels)

        let cutoffs = [1, 2, 3, 4, 6, 9, 10, 12, 18, 24, 30].map(LogicalTime.init)
        let rows = await WaitCurve.build(
            ledger: ledger,
            cutoffs: cutoffs,
            alpha: alpha,
            selectivityTolerance: tolerance
        )
        printCurve(rows)
        print("  bracket narrows monotonically: \(WaitCurve.narrowsMonotonically(rows))")
        print("""
          Part B's bracket closed because its population stopped growing. This one does not. The
          ceiling does not fall steadily — it goes 1.0000, 0.3750, 0.5000, 0.5714, 0.6500 and only
          then starts down, because each new admission adds unlabelled weight faster than the
          returning labels remove it. The floor is still 0.0000 at t12, four ticks after Part B had
          settled and withdrawn. At t30, with one admission outstanding, the bracket is still
          0.0714 wide. **A channel that never stops exploring never converges.** Deciding to stop is
          a scheduling decision rather than a statistical one, and this is where it shows up as a
          number.
        """)
    }

    // MARK: - D

    static func partD() async throws {
        header("D. A real channel's spend, audited by depth")

        let region = try ExplorationRegion(lowerBound: 0.05, threshold: 0.30, frequency: 0.5)
        let channel = try ExplorationChannel(
            region: region,
            budget: 0.30,
            costModel: LinearExplorationCost(unitCost: 0.02)
        )
        let candidates = (0..<40).map { index in
            RefusalCandidate(
                id: "req-\(String(format: "%02d", index))",
                score: 0.30 - 0.006 * Double(index + 1),
                threshold: 0.30
            )
        }
        let rulings = await channel.consider(candidates)
        let ledger = ExplorationLedger()
        for (candidate, ruling) in zip(candidates, rulings) {
            await ledger.record(candidate, ruling: ruling)
        }
        let admitted = await ledger.allEntries
        print("  channel considered \(candidates.count), admitted \(admitted.count), "
            + "spent \(money(await channel.spent)) of \(money(await channel.budget))")

        // Verification reaches the shallow end first and has not touched the deep end at all.
        for entry in admitted where entry.depth <= 0.16 {
            await ledger.label(entry.id, loss: entry.depth > 0.10 ? 1 : 0)
        }
        let entries = await ledger.allEntries
        let plan = ExplorationAuditPlan(
            edges: [0.08, 0.16],
            lossThreshold: 0.5,
            gate: Fixtures.gate
        )
        let built = try await ExplorationReturnAudit.ledger(
            from: entries,
            plan: plan,
            admittedAt: { _ in LogicalTime(0) },
            returnedAt: { LogicalTime(1 + Int($0.depth * 100)) }
        )
        let snapshot = await built.ledger.snapshot(asOf: LogicalTime(99))
        print("  channel's own view: \(await ledger.yield(budget: 0.30).summary)")
        reportD(snapshot)
    }

    static func reportD(_ snapshot: LedgerSnapshot) {
        print("  pooled return rate: \(percent(snapshot.returnRate ?? 0))")
        for band in snapshot.regions {
            print("    \(band) -> \(percent(snapshot.returnRate(in: band) ?? 0))")
        }
        guard let risk = CorrectedRisk.estimate(from: snapshot, selectivityTolerance: tolerance) else {
            fatalError("the audit produced no reading")
        }
        print("  diagnosis: \(risk.diagnosis)")
        print("  reading:   \(risk.summary)")
        print("  re-audit at alpha \(fixed(alpha)): \(ReauditVerdict.reaudit(risk, alpha: alpha))")
        print("""
          The channel reports a labelled count and a spend and is content. Split by depth, the same
          spend says something it could not: the deep band — the expensive labels, the only reason
          the region was widened past the shallow end — has returned nothing. **The point estimate is
          withheld rather than computed**, because reweighting what came back would be reweighting
          the cheap end of a band and calling it the band.
        """)
    }

    // MARK: - printing

    static func printCurve(_ rows: [WaitCurve.Row]) {
        print("  cutoff  back  out   floor   ceiling   width    point     diagnosis    verdict")
        for row in rows {
            let risk = row.risk
            print("  "
                + pad("t\(row.cutoff.tick)", 7)
                + pad("\(row.returned)", 6)
                + pad("\(row.pending)", 6)
                + pad(fixed(risk?.lower), 8)
                + pad(fixed(risk?.upper), 10)
                + pad(fixed(risk?.width), 9)
                + pad(pointText(risk), 10)
                + pad(diagnosisText(risk), 13)
                + verdictText(row.verdict))
        }
    }

    static func diagnosisText(_ risk: CorrectedRisk?) -> String {
        guard let risk else { return "—" }
        switch risk.diagnosis {
        case .noAdmissions: return "none"
        case .complete: return "complete"
        case .selectiveByRegion: return "selective"
        case .incomplete: return "incomplete"
        }
    }

    static func pointText(_ risk: CorrectedRisk?) -> String {
        guard let risk else { return "—" }
        return risk.pointEstimate.map { fixed($0) } ?? "withheld"
    }

    static func verdictText(_ verdict: ReauditVerdict?) -> String {
        guard let verdict else { return "—" }
        switch verdict {
        case .holds: return "holds"
        case .withdrawn: return "withdrawn"
        case .undetermined: return "undetermined"
        }
    }

    static func pad(_ text: String, _ width: Int) -> String {
        text.count >= width ? text + " " : text + String(repeating: " ", count: width - text.count)
    }

    static func fixed(_ value: Double?) -> String {
        guard let value else { return "—" }
        return String(format: "%.4f", value)
    }

    static func percent(_ value: Double) -> String {
        String(format: "%.2f%%", value * 100)
    }

    static func money(_ value: Double) -> String {
        String(format: "$%.4f", value)
    }

    static func header(_ title: String) {
        print("\n\(title)")
        print(String(repeating: "-", count: title.count))
    }
}
