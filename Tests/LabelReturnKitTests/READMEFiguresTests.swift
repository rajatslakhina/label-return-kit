import ExplorationChannelKit
import Foundation
@testable import LabelReturnExploration
@testable import LabelReturnKit
import Testing

/// Every number the README quotes, reconstructed from the same rules the demo uses.
///
/// The README is the part of a package people read and the part nothing checks. Pinning its figures
/// here means a change that moves them fails the build rather than quietly making the documentation
/// wrong — which is the failure mode a screenshot in a README has by construction.
@Suite("READMEFigures")
struct READMEFiguresTests {
    static let gate = GateFingerprint(identifier: "risk-gate", threshold: 0.30)
    static let alpha = 0.15
    static let tolerance = 0.15

    private static func isLoss(policy: Bool, index: Int) -> Bool {
        policy ? index % 8 == 3 : index % 3 == 1
    }

    private static func delay(isLoss: Bool, index: Int) -> Int {
        isLoss ? 9 + index % 4 : 2 + index % 3
    }

    private static func population() -> ([PendingAdmission], [ReturnedLabel]) {
        var admissions: [PendingAdmission] = []
        var labels: [ReturnedLabel] = []
        for (policy, count, probability, prefix) in [(true, 24, 1.0, "p"), (false, 8, 0.25, "e")]
            as [(Bool, Int, Double, String)] {
            for index in 0..<count {
                let id = "\(prefix)\(index)"
                let loss = isLoss(policy: policy, index: index)
                admissions.append(
                    PendingAdmission(
                        id: id,
                        region: policy ? "policy" : "explored",
                        admissionProbability: probability,
                        admittedAt: LogicalTime(0),
                        gate: gate
                    )
                )
                labels.append(
                    ReturnedLabel(
                        id: id,
                        outcome: loss ? .loss : .noLoss,
                        returnedAt: LogicalTime(delay(isLoss: loss, index: index)),
                        gate: gate
                    )
                )
            }
        }
        return (admissions, labels)
    }

    @Test("B — the floor climbs from 0.0000 to 0.2679 while the system does not change")
    func waitCurve() async throws {
        let (admissions, labels) = Self.population()
        let ledger = try ReturnLedger(admissions: admissions)
        await ledger.record(contentsOf: labels)
        let rows = await WaitCurve.build(
            ledger: ledger,
            cutoffs: [1, 2, 3, 4, 6, 9, 10, 12].map(LogicalTime.init),
            alpha: Self.alpha,
            selectivityTolerance: Self.tolerance
        )

        #expect(rows.map(\.returned) == [0, 10, 17, 26, 26, 27, 28, 32])
        #expect(rows.map(\.pending) == [32, 22, 15, 6, 6, 5, 4, 0])
        #expect(rows.map { fixed($0.risk?.lower) } == ["0.0000", "0.0000", "0.0000", "0.0000", "0.0000", "0.0714", "0.1429", "0.2679"])
        #expect(rows.map { fixed($0.risk?.upper) } == ["1.0000", "0.6607", "0.5357", "0.2679", "0.2679", "0.2679", "0.2679", "0.2679"])

        // The point estimate is offered at t2 and reads zero — the flattering half of the labels.
        #expect(rows[1].risk?.pointEstimate == 0)
        #expect(rows[1].risk?.diagnosis == .incomplete(pendingFraction: 22.0 / 32.0))

        // It flickers: withheld at t3, t4 and t6, offered again at t9.
        #expect([2, 3, 4].allSatisfy { rows[$0].risk?.pointEstimate == nil })
        #expect(rows[5].risk?.pointEstimate != nil)

        // The truth, and the verdict that only arrives once everything is back.
        #expect(fixed(rows[7].risk?.lower) == "0.2679")
        #expect(rows[7].risk?.width == 0)
        #expect(rows[7].risk?.diagnosis == .complete)
        #expect(WaitCurve.firstSettled(in: rows)?.cutoff == LogicalTime(12))
        #expect(rows[7].verdict == .withdrawn(lower: 15.0 / 56.0, alpha: Self.alpha))
        #expect(WaitCurve.narrowsMonotonically(rows))
    }

    @Test("D — the deep band has returned nothing and a pooled rate cannot say so")
    func depthAudit() async throws {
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
        let explorationLedger = ExplorationLedger()
        for (candidate, ruling) in zip(candidates, rulings) {
            await explorationLedger.record(candidate, ruling: ruling)
        }
        let admitted = await explorationLedger.allEntries
        #expect(admitted.count == 17)
        #expect(fixed(await channel.spent) == "0.0443")

        for entry in admitted where entry.depth <= 0.16 {
            await explorationLedger.label(entry.id, loss: entry.depth > 0.10 ? 1 : 0)
        }
        let built = try await ExplorationReturnAudit.ledger(
            from: await explorationLedger.allEntries,
            plan: ExplorationAuditPlan(edges: [0.08, 0.16], lossThreshold: 0.5, gate: Self.gate),
            admittedAt: { _ in LogicalTime(0) },
            returnedAt: { LogicalTime(1 + Int($0.depth * 100)) }
        )
        let snapshot = await built.ledger.snapshot(asOf: LogicalTime(99))
        #expect(snapshot.regions.map(\.name) == ["depth0(0.0000, 0.0800]", "depth1(0.0800, 0.1600]", "depth2(0.1600, ∞)"])
        #expect(percent(snapshot.returnRate) == "64.71%")
        #expect(snapshot.returnRate(in: "depth0(0.0000, 0.0800]") == 1)
        #expect(snapshot.returnRate(in: "depth1(0.0800, 0.1600]") == 1)
        #expect(snapshot.returnRate(in: "depth2(0.1600, ∞)") == 0)

        let risk = try #require(CorrectedRisk.estimate(from: snapshot, selectivityTolerance: Self.tolerance))
        #expect(risk.summary == "[0.2941, 0.6471] width 0.3529, point withheld, ESS 11.00")
        #expect(risk.pointEstimate == nil)
        #expect(ReauditVerdict.reaudit(risk, alpha: Self.alpha).description
            == "withdrawn — floor 0.2941 already exceeds 0.1500")
    }

    private func fixed(_ value: Double?) -> String {
        guard let value else { return "—" }
        return String(format: "%.4f", value)
    }

    private func percent(_ value: Double?) -> String {
        guard let value else { return "—" }
        return String(format: "%.2f%%", value * 100)
    }
}
