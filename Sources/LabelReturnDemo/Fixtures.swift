import Foundation
import LabelReturnKit

/// Deterministic traffic. Every figure this demo prints is a pure function of what is in here, so a
/// second run on another machine prints the same thing and a test can assert on it.
enum Fixtures {
    static let gate = GateFingerprint(identifier: "risk-gate", threshold: 0.30)
    static let movedGate = GateFingerprint(identifier: "risk-gate", threshold: 0.22)

    static let policy = RegionKey("policy")
    static let explored = RegionKey("explored")

    /// Whether a request turns out badly. Fixed by index so the population's true loss rate is a
    /// known number rather than something the demo discovers and then reports as a finding.
    static func isLoss(region: RegionKey, index: Int) -> Bool {
        region == policy ? index % 8 == 3 : index % 3 == 1
    }

    /// How long verification takes.
    ///
    /// **This is the mechanism the whole demo is about.** A clean outcome is confirmed quickly — no
    /// one escalates an answer that worked. A bad one surfaces through a complaint, a retraction or
    /// a downstream failure, and that takes far longer. So the labels that arrive first are
    /// systematically the flattering ones, and any book closed early is closed on them.
    static func delay(isLoss: Bool, index: Int) -> Int {
        isLoss ? 9 + index % 4 : 2 + index % 3
    }

    static func admissions(
        region: RegionKey,
        count: Int,
        probability: Double,
        prefix: String,
        admittedAt: @escaping (Int) -> LogicalTime
    ) -> [PendingAdmission] {
        (0..<count).map { index in
            PendingAdmission(
                id: "\(prefix)\(index)",
                region: region,
                admissionProbability: probability,
                admittedAt: admittedAt(index),
                gate: gate
            )
        }
    }

    static func labels(for admissions: [PendingAdmission]) -> [ReturnedLabel] {
        admissions.enumerated().map { index, admission in
            let loss = isLoss(region: admission.region, index: index)
            return ReturnedLabel(
                id: admission.id,
                outcome: loss ? .loss : .noLoss,
                returnedAt: LogicalTime(admission.admittedAt.tick + delay(isLoss: loss, index: index)),
                gate: gate
            )
        }
    }

    /// A population admitted all at once: 24 turns the gate answered on its own, and 8 refusals an
    /// exploration channel admitted at one in four.
    static func settledPopulation() -> (admissions: [PendingAdmission], labels: [ReturnedLabel]) {
        let policyAdmissions = admissions(
            region: policy,
            count: 24,
            probability: 1.0,
            prefix: "p",
            admittedAt: { _ in LogicalTime(0) }
        )
        let exploredAdmissions = admissions(
            region: explored,
            count: 8,
            probability: 0.25,
            prefix: "e",
            admittedAt: { _ in LogicalTime(0) }
        )
        let all = policyAdmissions + exploredAdmissions
        return (all, labels(for: policyAdmissions) + labels(for: exploredAdmissions))
    }

    /// The same traffic, still arriving. Two policy turns and one explored refusal land every other
    /// tick for the length of the sweep.
    static func openPopulation() -> (admissions: [PendingAdmission], labels: [ReturnedLabel]) {
        let policyAdmissions = admissions(
            region: policy,
            count: 24,
            probability: 1.0,
            prefix: "p",
            admittedAt: { LogicalTime($0 / 2 * 2) }
        )
        let exploredAdmissions = admissions(
            region: explored,
            count: 8,
            probability: 0.25,
            prefix: "e",
            admittedAt: { LogicalTime($0 * 3) }
        )
        let all = policyAdmissions + exploredAdmissions
        return (all, labels(for: policyAdmissions) + labels(for: exploredAdmissions))
    }
}
