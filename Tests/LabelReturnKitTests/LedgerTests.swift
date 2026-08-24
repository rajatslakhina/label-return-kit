import Foundation
@testable import LabelReturnKit
import Testing

@Suite("ReturnLedger construction")
struct LedgerConstructionTests {
    @Test("a duplicate id makes every later match ambiguous")
    func duplicate() {
        #expect(throws: LabelReturnError.duplicateAdmission("a")) {
            _ = try ReturnLedger(admissions: [Fix.admission("a"), Fix.admission("a")])
        }
    }

    @Test("a request with no chance of admission cannot be reweighted")
    func zeroProbability() {
        #expect(throws: LabelReturnError.invalidAdmissionProbability(id: "a", probability: 0)) {
            _ = try ReturnLedger(admissions: [Fix.admission("a", probability: 0)])
        }
        #expect(throws: LabelReturnError.invalidAdmissionProbability(id: "b", probability: 1.5)) {
            _ = try ReturnLedger(admissions: [Fix.admission("b", probability: 1.5)])
        }
    }

    @Test("an empty ledger is legal and has a horizon of zero")
    func emptyHorizon() async throws {
        let ledger = try ReturnLedger(admissions: [])
        #expect(await ledger.horizon == LogicalTime(0))
        #expect(await ledger.snapshot(asOf: LogicalTime(9)).admissionCount == 0)
    }
}

@Suite("ReturnLedger recording")
struct LedgerRecordingTests {
    private func ledger() throws -> ReturnLedger {
        try ReturnLedger(admissions: [Fix.admission("a"), Fix.admission("b", at: 2)])
    }

    @Test("a label for a request nobody admitted is somebody else's evidence")
    func unmatched() async throws {
        let ledger = try ledger()
        #expect(await ledger.record(Fix.label("z", .loss, at: 3)) == .rejected(.unmatched("z")))
        #expect(await ledger.declined == [.unmatched("z")])
    }

    @Test("the first label stands")
    func duplicate() async throws {
        let ledger = try ledger()
        #expect(await ledger.record(Fix.label("a", .noLoss, at: 3)).wasAccepted)
        let second = await ledger.record(Fix.label("a", .loss, at: 4))
        #expect(second == .rejected(.duplicate(id: "a", existing: .noLoss, arriving: .loss)))
        let snapshot = await ledger.snapshot(asOf: LogicalTime(9))
        #expect(snapshot.returned.first?.outcome == .noLoss)
    }

    @Test("a label naming a rule that has been replaced is refused rather than merged")
    func staleGate() async throws {
        let ledger = try ledger()
        let outcome = await ledger.record(Fix.label("a", .loss, at: 3, gate: Fix.other))
        #expect(outcome == .rejected(.staleGate(id: "a", admitted: Fix.gate, returned: Fix.other)))
    }

    @Test("a label at or before its own admission is a clock fault")
    func notAfter() async throws {
        let ledger = try ledger()
        #expect(
            await ledger.record(Fix.label("b", .loss, at: 2))
                == .rejected(.notAfterAdmission(id: "b", admittedAt: LogicalTime(2), returnedAt: LogicalTime(2)))
        )
        #expect(
            await ledger.record(Fix.label("b", .loss, at: 1))
                == .rejected(.notAfterAdmission(id: "b", admittedAt: LogicalTime(2), returnedAt: LogicalTime(1)))
        )
        #expect(await ledger.declined.count == 2)
    }

    @Test("a batch returns one outcome per label, in order")
    func batch() async throws {
        let ledger = try ledger()
        let outcomes = await ledger.record(contentsOf: [
            Fix.label("a", .loss, at: 1),
            Fix.label("z", .loss, at: 1),
            Fix.label("b", .noLoss, at: 3)
        ])
        #expect(outcomes.map(\.wasAccepted) == [true, false, true])
    }

    @Test("horizon is the last tick at which anything happened")
    func horizon() async throws {
        let ledger = try ledger()
        #expect(await ledger.horizon == LogicalTime(2))
        await ledger.record(Fix.label("b", .loss, at: 11))
        #expect(await ledger.horizon == LogicalTime(11))
    }
}

@Suite("LedgerSnapshot")
struct SnapshotTests {
    @Test("nothing that had not happened yet is in the picture")
    func asOf() async throws {
        let ledger = try ReturnLedger(admissions: [Fix.admission("a"), Fix.admission("b", at: 5)])
        await ledger.record(Fix.label("a", .loss, at: 4))

        let early = await ledger.snapshot(asOf: LogicalTime(2))
        #expect(early.admissionCount == 1)
        #expect(early.returned.isEmpty)
        #expect(early.pending.map(\.id) == ["a"])

        let mid = await ledger.snapshot(asOf: LogicalTime(4))
        #expect(mid.returned.map(\.id) == ["a"])
        #expect(mid.pending.isEmpty)

        let late = await ledger.snapshot(asOf: LogicalTime(6))
        #expect(late.admissionCount == 2)
        #expect(late.pending.map(\.id) == ["b"])
    }

    @Test("weights are counted in population members rather than requests")
    func weights() {
        let snapshot = LedgerSnapshot(
            asOf: LogicalTime(9),
            returned: [Fix.record("a", .loss, probability: 0.25), Fix.record("b", .noLoss)],
            pending: [Fix.admission("c", probability: 0.5)]
        )
        #expect(snapshot.returnedWeight == 5)
        #expect(snapshot.pendingWeight == 2)
        #expect(snapshot.totalWeight == 7)
        #expect(snapshot.returnedLossWeight == 4)
        #expect(snapshot.admissionCount == 3)
    }

    @Test("a record knows how long it took to come back")
    func delay() {
        #expect(Fix.record("a", .loss, at: 7).delay == 7)
        #expect(Fix.record("a", .loss, at: 7).id == "a")
    }

    @Test("regions come back in first-admission order, without repeats")
    func regions() {
        let snapshot = LedgerSnapshot(
            asOf: LogicalTime(9),
            returned: [Fix.record("a", .loss, region: "x"), Fix.record("b", .noLoss, region: "y")],
            pending: [Fix.admission("c", region: "x"), Fix.admission("d", region: "z")]
        )
        #expect(snapshot.regions == ["x", "y", "z"])
        #expect(snapshot.returnRate(in: "x") == 0.5)
        #expect(snapshot.returnRate(in: "y") == 1)
        #expect(snapshot.returnRate(in: "z") == 0)
        #expect(snapshot.returnRate(in: "absent") == nil)
        #expect(snapshot.returnRate == 0.5)
    }

    @Test("an empty snapshot has no rate rather than a rate of zero")
    func emptyRate() {
        #expect(Fix.empty.returnRate == nil)
        #expect(Fix.empty.regions.isEmpty)
        #expect(Fix.empty.totalWeight == 0)
    }
}
