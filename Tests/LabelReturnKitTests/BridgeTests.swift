import ExplorationChannelKit
import Foundation
@testable import LabelReturnExploration
@testable import LabelReturnKit
import Testing

@Suite("DepthBanding")
struct DepthBandingTests {
    @Test("a depth falls in the first band whose edge it does not exceed")
    func bands() {
        let edges = [0.08, 0.16]
        #expect(DepthBanding.band(forDepth: 0.01, edges: edges) == RegionKey("depth0(0.0000, 0.0800]"))
        #expect(DepthBanding.band(forDepth: 0.08, edges: edges) == RegionKey("depth0(0.0000, 0.0800]"))
        #expect(DepthBanding.band(forDepth: 0.09, edges: edges) == RegionKey("depth1(0.0800, 0.1600]"))
        #expect(DepthBanding.band(forDepth: 0.99, edges: edges) == RegionKey("depth2(0.1600, ∞)"))
    }

    @Test("no edges at all puts everything in one open band")
    func noEdges() {
        #expect(DepthBanding.band(forDepth: 0.5, edges: []) == RegionKey("depth0(0.0000, ∞)"))
    }
}

@Suite("ExplorationReturnAudit")
struct ExplorationReturnAuditTests {
    private let plan = ExplorationAuditPlan(edges: [0.1], lossThreshold: 0.5, gate: Fix.gate)

    private func entries() -> [ExplorationEntry] {
        [
            ExplorationEntry(id: "a", depth: 0.05, cost: 0.01, admissionProbability: 0.5, stratum: nil, observedLoss: 0),
            ExplorationEntry(id: "b", depth: 0.05, cost: 0.01, admissionProbability: 0.5, stratum: nil, observedLoss: 1),
            ExplorationEntry(id: "c", depth: 0.4, cost: 0.02, admissionProbability: 0.5, stratum: nil, observedLoss: nil)
        ]
    }

    @Test("the plan carries the three things the channel does not record")
    func plan_() {
        #expect(plan.edges == [0.1])
        #expect(plan.lossThreshold == 0.5)
        #expect(plan.gate == Fix.gate)
    }

    @Test("entries become admissions banded by depth, timed by the caller")
    func admissions() {
        let built = ExplorationReturnAudit.admissions(
            from: entries(),
            plan: plan,
            admittedAt: { LogicalTime($0.id == "c" ? 2 : 0) }
        )
        #expect(built.map(\.id) == ["a", "b", "c"])
        #expect(built.map(\.region) == ["depth0(0.0000, 0.1000]", "depth0(0.0000, 0.1000]", "depth1(0.1000, ∞)"])
        #expect(built.map(\.admissionProbability) == [0.5, 0.5, 0.5])
        #expect(built[2].admittedAt == LogicalTime(2))
        #expect(built[0].gate == Fix.gate)
    }

    @Test("an unlabelled entry produces no label, and continuous loss collapses at the boundary")
    func labels() {
        let built = ExplorationReturnAudit.labels(from: entries(), plan: plan, returnedAt: { _ in LogicalTime(5) })
        #expect(built.map(\.id) == ["a", "b"])
        #expect(built.map(\.outcome) == [.noLoss, .loss])
        #expect(built[0].returnedAt == LogicalTime(5))
        #expect(built[0].gate == Fix.gate)
    }

    @Test("the deep band having returned nothing is what a pooled rate cannot say")
    func ledger() async throws {
        let built = try await ExplorationReturnAudit.ledger(
            from: entries(),
            plan: plan,
            admittedAt: { _ in LogicalTime(0) },
            returnedAt: { LogicalTime(1 + Int($0.depth * 10)) }
        )
        #expect(built.outcomes.map(\.wasAccepted) == [true, true])
        let snapshot = await built.ledger.snapshot(asOf: LogicalTime(99))
        #expect(snapshot.returnRate == 2.0 / 3.0)
        #expect(snapshot.returnRate(in: "depth0(0.0000, 0.1000]") == 1)
        #expect(snapshot.returnRate(in: "depth1(0.1000, ∞)") == 0)

        let risk = try #require(CorrectedRisk.estimate(from: snapshot, selectivityTolerance: 0.15))
        #expect(risk.pointEstimate == nil)
        #expect(risk.diagnosis == .selectiveByRegion(worst: "depth1(0.1000, ∞)", returnRate: 0, pooled: 2.0 / 3.0))
    }

    @Test("a duplicate entry id is refused at construction rather than matched ambiguously")
    func duplicateEntries() async {
        let duplicated = entries() + [entries()[0]]
        var thrown: Error?
        do {
            _ = try await ExplorationReturnAudit.ledger(
                from: duplicated,
                plan: plan,
                admittedAt: { _ in LogicalTime(0) },
                returnedAt: { _ in LogicalTime(1) }
            )
        } catch {
            thrown = error
        }
        #expect(thrown as? LabelReturnError == .duplicateAdmission("a"))
    }
}
