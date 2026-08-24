import Foundation
@testable import LabelReturnKit
import Testing

@Suite("CorrectedRisk")
struct CorrectedRiskTests {
    @Test("nothing admitted reads as nothing rather than as a risk of zero")
    func noReading() {
        #expect(CorrectedRisk.estimate(from: Fix.empty, selectivityTolerance: 0.1) == nil)
    }

    @Test("the floor is exactly the figure produced by closing the books")
    func floorIsClosedBooks() throws {
        let snapshot = LedgerSnapshot(
            asOf: LogicalTime(9),
            returned: [Fix.record("a", .loss), Fix.record("b", .noLoss), Fix.record("c", .noLoss)],
            pending: [Fix.admission("d")]
        )
        let risk = try #require(CorrectedRisk.estimate(from: snapshot, selectivityTolerance: 0.5))
        // One loss over four population members, counting the outstanding one as clean.
        #expect(risk.lower == 0.25)
        #expect(risk.upper == 0.5)
        #expect(risk.width == 0.25)
        #expect(risk.totalWeight == 4)
        #expect(risk.pendingWeight == 1)
        #expect(risk.unobservedShare == 0.25)
        // The point estimate ignores the outstanding member entirely.
        #expect(risk.pointEstimate == 1.0 / 3.0)
        #expect(risk.effectiveSampleSize == 3)
    }

    @Test("a complete ledger has zero width and the point estimate agrees with both ends")
    func complete() throws {
        let snapshot = LedgerSnapshot(
            asOf: LogicalTime(9),
            returned: [Fix.record("a", .loss), Fix.record("b", .noLoss)],
            pending: []
        )
        let risk = try #require(CorrectedRisk.estimate(from: snapshot, selectivityTolerance: 0.1))
        #expect(risk.lower == 0.5)
        #expect(risk.upper == 0.5)
        #expect(risk.pointEstimate == 0.5)
        #expect(risk.diagnosis == .complete)
        #expect(risk.summary == "[0.5000, 0.5000] width 0.0000, point 0.5000, ESS 2.00")
    }

    @Test("a selective return process withholds the point estimate and keeps the bracket")
    func selective() throws {
        let snapshot = LedgerSnapshot(
            asOf: LogicalTime(9),
            returned: [Fix.record("a", .loss, region: "x"), Fix.record("b", .noLoss, region: "x")],
            pending: [Fix.admission("c", region: "y"), Fix.admission("d", region: "y")]
        )
        let risk = try #require(CorrectedRisk.estimate(from: snapshot, selectivityTolerance: 0.1))
        #expect(risk.pointEstimate == nil)
        #expect(risk.lower == 0.25)
        #expect(risk.upper == 0.75)
        #expect(risk.summary == "[0.2500, 0.7500] width 0.5000, point withheld, ESS 2.00")
    }

    @Test("no labels back at all is a bracket of everything and no point estimate")
    func nothingBack() throws {
        let snapshot = LedgerSnapshot(asOf: LogicalTime(1), returned: [], pending: [Fix.admission("a")])
        let risk = try #require(CorrectedRisk.estimate(from: snapshot, selectivityTolerance: 0.5))
        #expect(risk.lower == 0)
        #expect(risk.upper == 1)
        #expect(risk.pointEstimate == nil)
        #expect(risk.effectiveSampleSize == 0)
    }

    @Test("one heavy observation carries less than its raw count suggests")
    func kish() {
        #expect(CorrectedRisk.kishSize(of: [1, 1, 1, 1]) == 4)
        #expect(CorrectedRisk.kishSize(of: []) == 0)
        let mixed = CorrectedRisk.kishSize(of: [1, 1, 100])
        #expect(mixed > 1 && mixed < 1.1)
    }

    @Test("reweighting counts an unlikely admission for as many members as it stands for")
    func reweighting() throws {
        let snapshot = LedgerSnapshot(
            asOf: LogicalTime(9),
            returned: [Fix.record("a", .loss, probability: 0.25), Fix.record("b", .noLoss)],
            pending: []
        )
        let risk = try #require(CorrectedRisk.estimate(from: snapshot, selectivityTolerance: 0.5))
        // The explored loss stands for four members against the one clean member.
        #expect(risk.lower == 0.8)
        #expect(risk.pointEstimate == 0.8)
    }
}

@Suite("ReauditVerdict")
struct ReauditVerdictTests {
    private func risk(lower: Double, upper: Double) -> CorrectedRisk {
        CorrectedRisk(
            lower: lower,
            upper: upper,
            pointEstimate: nil,
            effectiveSampleSize: 1,
            totalWeight: 4,
            pendingWeight: 1,
            diagnosis: .complete
        )
    }

    @Test("a budget above the ceiling holds however the outstanding labels land")
    func holds() {
        let verdict = ReauditVerdict.reaudit(risk(lower: 0.1, upper: 0.2), alpha: 0.3)
        #expect(verdict == .holds(margin: 0.3 - 0.2))
        #expect(verdict.isSettled)
        #expect(verdict.description == "holds with 0.1000 to spare")
    }

    @Test("a budget below the floor is already broken")
    func withdrawn() {
        let verdict = ReauditVerdict.reaudit(risk(lower: 0.4, upper: 0.6), alpha: 0.3)
        #expect(verdict == .withdrawn(lower: 0.4, alpha: 0.3))
        #expect(verdict.isSettled)
        #expect(verdict.description == "withdrawn — floor 0.4000 already exceeds 0.3000")
    }

    @Test("a budget inside the interval is unsettled, and says how much is unmeasured")
    func undetermined() {
        let verdict = ReauditVerdict.reaudit(risk(lower: 0.1, upper: 0.6), alpha: 0.3)
        #expect(verdict == .undetermined(lower: 0.1, upper: 0.6, alpha: 0.3, unobservedShare: 0.25))
        #expect(!verdict.isSettled)
        #expect(
            verdict.description
                == "undetermined — 0.3000 sits inside [0.1000, 0.6000], 25.00% of the population unobserved"
        )
    }

    @Test("a budget exactly at the ceiling holds")
    func boundary() {
        #expect(ReauditVerdict.reaudit(risk(lower: 0.1, upper: 0.3), alpha: 0.3) == .holds(margin: 0))
        #expect(!ReauditVerdict.reaudit(risk(lower: 0.3, upper: 0.4), alpha: 0.3).isSettled)
    }
}
