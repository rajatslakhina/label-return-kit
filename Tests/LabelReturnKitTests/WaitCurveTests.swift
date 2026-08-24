import Foundation
@testable import LabelReturnKit
import Testing

@Suite("WaitCurve")
struct WaitCurveTests {
    private func settledLedger() throws -> ReturnLedger {
        try ReturnLedger(admissions: [
            Fix.admission("a"),
            Fix.admission("b"),
            Fix.admission("c"),
            Fix.admission("d")
        ])
    }

    @Test("a cutoff before anything was admitted reads as nothing at all")
    func beforeAnything() async throws {
        let ledger = try ReturnLedger(admissions: [Fix.admission("a", at: 5)])
        let rows = await WaitCurve.build(
            ledger: ledger,
            cutoffs: [LogicalTime(1)],
            alpha: 0.1,
            selectivityTolerance: 0.5
        )
        #expect(rows.count == 1)
        #expect(rows[0].risk == nil)
        #expect(rows[0].verdict == nil)
        #expect(rows[0].returned == 0)
        #expect(rows[0].pending == 0)
        #expect(rows[0].cutoff == LogicalTime(1))
    }

    @Test("the floor climbs and the ceiling falls as the slow labels land")
    func climbs() async throws {
        let ledger = try settledLedger()
        // Clean answers confirm quickly; the loss takes far longer, which is the whole mechanism.
        await ledger.record(contentsOf: [
            Fix.label("a", .noLoss, at: 2),
            Fix.label("b", .noLoss, at: 2),
            Fix.label("c", .noLoss, at: 3),
            Fix.label("d", .loss, at: 9)
        ])
        let rows = await WaitCurve.build(
            ledger: ledger,
            cutoffs: [1, 2, 3, 9].map(LogicalTime.init),
            alpha: 0.1,
            selectivityTolerance: 0.9
        )
        #expect(rows.map { $0.risk?.lower } == [0, 0, 0, 0.25])
        #expect(rows.map { $0.risk?.upper } == [1, 0.5, 0.25, 0.25])
        #expect(WaitCurve.narrowsMonotonically(rows))
    }

    @Test("a population still growing does not converge")
    func doesNotConverge() async throws {
        let ledger = try ReturnLedger(admissions: [
            Fix.admission("a", at: 0),
            Fix.admission("b", at: 4),
            Fix.admission("c", at: 4)
        ])
        await ledger.record(Fix.label("a", .noLoss, at: 2))
        let rows = await WaitCurve.build(
            ledger: ledger,
            cutoffs: [2, 5].map(LogicalTime.init),
            alpha: 0.1,
            selectivityTolerance: 0.9
        )
        // The ceiling was 0 with everything back; two fresh admissions push it to 2/3.
        #expect(rows.map { $0.risk?.upper } == [0, 2.0 / 3.0])
        #expect(!WaitCurve.narrowsMonotonically(rows))
    }

    @Test("a curve of readings that never settles says so")
    func neverSettles() async throws {
        let ledger = try settledLedger()
        await ledger.record(Fix.label("a", .loss, at: 2))
        let rows = await WaitCurve.build(
            ledger: ledger,
            cutoffs: [2].map(LogicalTime.init),
            alpha: 0.5,
            selectivityTolerance: 0.9
        )
        #expect(WaitCurve.firstSettled(in: rows) == nil)
    }

    @Test("the first settled cutoff is the answer to how long to wait")
    func firstSettled() async throws {
        let ledger = try settledLedger()
        await ledger.record(contentsOf: [
            Fix.label("a", .noLoss, at: 2),
            Fix.label("b", .noLoss, at: 2),
            Fix.label("c", .noLoss, at: 2),
            Fix.label("d", .noLoss, at: 8)
        ])
        let rows = await WaitCurve.build(
            ledger: ledger,
            cutoffs: [2, 8].map(LogicalTime.init),
            alpha: 0.1,
            selectivityTolerance: 0.9
        )
        let settled = WaitCurve.firstSettled(in: rows)
        #expect(settled?.cutoff == LogicalTime(8))
        #expect(settled?.verdict == .holds(margin: 0.1))
    }

    @Test("rows with no reading are skipped rather than breaking the monotonicity check")
    func skipsEmptyRows() async throws {
        let ledger = try ReturnLedger(admissions: [Fix.admission("a", at: 5)])
        await ledger.record(Fix.label("a", .noLoss, at: 6))
        let rows = await WaitCurve.build(
            ledger: ledger,
            cutoffs: [1, 5, 6].map(LogicalTime.init),
            alpha: 0.5,
            selectivityTolerance: 0.9
        )
        #expect(rows[0].risk == nil)
        #expect(WaitCurve.narrowsMonotonically(rows))
    }

    @Test("a row is a plain value a caller can build")
    func rowInit() {
        let row = WaitCurve.Row(cutoff: LogicalTime(3), returned: 1, pending: 2, risk: nil, verdict: nil)
        #expect(row.cutoff == LogicalTime(3))
        #expect(row.returned == 1)
        #expect(row.pending == 2)
    }
}
