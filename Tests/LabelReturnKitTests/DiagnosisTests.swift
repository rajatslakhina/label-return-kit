import Foundation
@testable import LabelReturnKit
import Testing

@Suite("ReturnDiagnosis")
struct ReturnDiagnosisTests {
    @Test("an empty ledger is reported rather than answered")
    func noAdmissions() {
        let diagnosis = ReturnDiagnosis.diagnose(Fix.empty, tolerance: 0.1)
        #expect(diagnosis == .noAdmissions)
        #expect(!diagnosis.supportsPointEstimate)
        #expect(diagnosis.description == "no admissions — nothing to correct")
    }

    @Test("a complete ledger needs no correction")
    func complete() {
        let snapshot = LedgerSnapshot(asOf: LogicalTime(9), returned: [Fix.record("a", .loss)], pending: [])
        let diagnosis = ReturnDiagnosis.diagnose(snapshot, tolerance: 0.1)
        #expect(diagnosis == .complete)
        #expect(diagnosis.supportsPointEstimate)
        #expect(diagnosis.description == "complete — every admission labelled")
    }

    @Test("evenly outstanding labels still support a point estimate")
    func incomplete() {
        let snapshot = LedgerSnapshot(
            asOf: LogicalTime(9),
            returned: [Fix.record("a", .loss, region: "x"), Fix.record("b", .noLoss, region: "y")],
            pending: [Fix.admission("c", region: "x"), Fix.admission("d", region: "y")]
        )
        let diagnosis = ReturnDiagnosis.diagnose(snapshot, tolerance: 0.1)
        #expect(diagnosis == .incomplete(pendingFraction: 0.5))
        #expect(diagnosis.supportsPointEstimate)
        #expect(diagnosis.description == "incomplete — 50.00% of admissions outstanding")
    }

    @Test("one region conspicuously behind withholds the point estimate")
    func selective() {
        let snapshot = LedgerSnapshot(
            asOf: LogicalTime(9),
            returned: [Fix.record("a", .loss, region: "x"), Fix.record("b", .noLoss, region: "x")],
            pending: [Fix.admission("c", region: "y"), Fix.admission("d", region: "y")]
        )
        let diagnosis = ReturnDiagnosis.diagnose(snapshot, tolerance: 0.1)
        #expect(diagnosis == .selectiveByRegion(worst: "x", returnRate: 1, pooled: 0.5))
        #expect(!diagnosis.supportsPointEstimate)
        #expect(diagnosis.description == "selective — x returns 100.00% against 50.00% pooled")
    }

    @Test("the worst offender is the one furthest from the pooled rate")
    func worstOffender() {
        let snapshot = LedgerSnapshot(
            asOf: LogicalTime(9),
            returned: [
                Fix.record("a", .loss, region: "x"),
                Fix.record("b", .noLoss, region: "y"),
                Fix.record("c", .noLoss, region: "y")
            ],
            pending: [Fix.admission("d", region: "y"), Fix.admission("e", region: "z")]
        )
        // x returns 100%, y returns 66.67%, z returns 0%, pooled 60% — z is furthest.
        let offender = ReturnDiagnosis.worstOffender(snapshot, pooled: 0.6, tolerance: 0.1)
        #expect(offender?.region == "z")
        #expect(offender?.rate == 0)
    }

    @Test("nobody out of line returns nothing rather than the least-bad region")
    func noOffender() {
        let snapshot = LedgerSnapshot(
            asOf: LogicalTime(9),
            returned: [Fix.record("a", .loss, region: "x"), Fix.record("b", .noLoss, region: "y")],
            pending: [Fix.admission("c", region: "x"), Fix.admission("d", region: "y")]
        )
        #expect(ReturnDiagnosis.worstOffender(snapshot, pooled: 0.5, tolerance: 0.1) == nil)
    }

    @Test("tolerance is a strict boundary")
    func boundary() {
        let snapshot = LedgerSnapshot(
            asOf: LogicalTime(9),
            returned: [Fix.record("a", .loss, region: "x"), Fix.record("b", .noLoss, region: "x")],
            pending: [Fix.admission("c", region: "y"), Fix.admission("d", region: "y")]
        )
        // x deviates by exactly 0.5 from the pooled 0.5.
        #expect(ReturnDiagnosis.diagnose(snapshot, tolerance: 0.5) == .incomplete(pendingFraction: 0.5))
        #expect(ReturnDiagnosis.diagnose(snapshot, tolerance: 0.49) != .incomplete(pendingFraction: 0.5))
    }
}
