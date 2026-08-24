import Foundation
@testable import LabelReturnKit
import Testing

@Suite("LogicalTime")
struct LogicalTimeTests {
    @Test("orders by tick and prints as a tick")
    func ordering() {
        #expect(LogicalTime(1) < LogicalTime(2))
        #expect(!(LogicalTime(2) < LogicalTime(1)))
        #expect(LogicalTime(7).tick == 7)
        #expect(LogicalTime(7).description == "t7")
    }
}

@Suite("GateFingerprint")
struct GateFingerprintTests {
    @Test("a rule is not different for being an ulp away from itself")
    func rounding() {
        #expect(GateFingerprint(identifier: "g", threshold: 0.30000001) == GateFingerprint(identifier: "g", threshold: 0.3))
        #expect(GateFingerprint(identifier: "g", threshold: 0.3) != GateFingerprint(identifier: "g", threshold: 0.31))
        #expect(GateFingerprint(identifier: "g", threshold: 0.3).identifier == "g")
        #expect(GateFingerprint(identifier: "g", threshold: 0.3).description == "g@0.3000")
    }

    @Test("a different name is a different rule at the same threshold")
    func identity() {
        #expect(GateFingerprint(identifier: "a", threshold: 0.3) != GateFingerprint(identifier: "b", threshold: 0.3))
    }
}

@Suite("RegionKey")
struct RegionKeyTests {
    @Test("names itself, however it was written")
    func naming() {
        let literal: RegionKey = "policy"
        #expect(literal == RegionKey("policy"))
        #expect(literal.name == "policy")
        #expect(literal.description == "policy")
    }
}

@Suite("PendingAdmission")
struct PendingAdmissionTests {
    @Test("weight is how many population members one observation stands for")
    func weight() {
        #expect(Fix.admission("a", probability: 1).weight == 1)
        #expect(Fix.admission("a", probability: 0.25).weight == 4)
        #expect(Fix.admission("a").id == "a")
        #expect(Fix.admission("a", region: "z").region == RegionKey("z"))
        #expect(Fix.admission("a", at: 4).admittedAt == LogicalTime(4))
        #expect(Fix.admission("a").gate == Fix.gate)
    }
}

@Suite("LabelOutcome")
struct LabelOutcomeTests {
    @Test("two-valued, and says which")
    func values() {
        #expect(LabelOutcome.loss.lossValue == 1)
        #expect(LabelOutcome.noLoss.lossValue == 0)
        #expect(LabelOutcome.loss.description == "loss")
        #expect(LabelOutcome.noLoss.description == "no loss")
    }

    @Test("a returned label carries its own id, tick and rule")
    func label() {
        let label = Fix.label("a", .loss, at: 5)
        #expect(label.id == "a")
        #expect(label.outcome == .loss)
        #expect(label.returnedAt == LogicalTime(5))
        #expect(label.gate == Fix.gate)
    }
}

@Suite("LabelReturnError")
struct LabelReturnErrorTests {
    @Test("names the admission it could not accept")
    func descriptions() {
        #expect(LabelReturnError.duplicateAdmission("a").description == "duplicate admission id a")
        #expect(
            LabelReturnError.invalidAdmissionProbability(id: "a", probability: 0).description
                == "admission a has probability 0.0000, which is outside (0, 1]"
        )
    }
}

@Suite("ReturnRejection")
struct ReturnRejectionTests {
    @Test("every arm names its request")
    func ids() {
        #expect(ReturnRejection.unmatched("a").id == "a")
        #expect(ReturnRejection.duplicate(id: "b", existing: .loss, arriving: .noLoss).id == "b")
        #expect(ReturnRejection.staleGate(id: "c", admitted: Fix.gate, returned: Fix.other).id == "c")
        #expect(
            ReturnRejection.notAfterAdmission(id: "d", admittedAt: LogicalTime(2), returnedAt: LogicalTime(1)).id == "d"
        )
    }

    @Test("every arm says something different about the system upstream")
    func descriptions() {
        #expect(ReturnRejection.unmatched("a").description == "a: no admission on file")
        #expect(
            ReturnRejection.duplicate(id: "b", existing: .loss, arriving: .noLoss).description
                == "b: already labelled loss, arriving no loss"
        )
        #expect(
            ReturnRejection.staleGate(id: "c", admitted: Fix.gate, returned: Fix.other).description
                == "c: admitted under g@0.3000, label claims g@0.2000"
        )
        #expect(
            ReturnRejection.notAfterAdmission(id: "d", admittedAt: LogicalTime(2), returnedAt: LogicalTime(1)).description
                == "d: returned t1, admitted t2 — not after"
        )
    }
}

@Suite("RecordOutcome")
struct RecordOutcomeTests {
    @Test("reports acceptance and carries the reason when it declines")
    func arms() {
        let accepted = RecordOutcome.accepted
        let rejected = RecordOutcome.rejected(.unmatched("a"))
        #expect(accepted.wasAccepted)
        #expect(!rejected.wasAccepted)
        #expect(accepted.rejection == nil)
        #expect(rejected.rejection == .unmatched("a"))
        #expect(accepted.description == "accepted")
        #expect(rejected.description == "rejected — a: no admission on file")
    }
}
