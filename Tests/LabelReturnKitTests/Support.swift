import Foundation
@testable import LabelReturnKit

enum Fix {
    static let gate = GateFingerprint(identifier: "g", threshold: 0.3)
    static let other = GateFingerprint(identifier: "g", threshold: 0.2)

    static func admission(
        _ id: String,
        region: RegionKey = "r",
        probability: Double = 1,
        at tick: Int = 0,
        gate: GateFingerprint = Fix.gate
    ) -> PendingAdmission {
        PendingAdmission(
            id: id,
            region: region,
            admissionProbability: probability,
            admittedAt: LogicalTime(tick),
            gate: gate
        )
    }

    static func label(
        _ id: String,
        _ outcome: LabelOutcome,
        at tick: Int,
        gate: GateFingerprint = Fix.gate
    ) -> ReturnedLabel {
        ReturnedLabel(id: id, outcome: outcome, returnedAt: LogicalTime(tick), gate: gate)
    }

    static func record(_ id: String, _ outcome: LabelOutcome, probability: Double = 1, region: RegionKey = "r", at tick: Int = 1) -> ReturnRecord {
        ReturnRecord(
            admission: admission(id, region: region, probability: probability),
            outcome: outcome,
            returnedAt: LogicalTime(tick)
        )
    }

    static let empty = LedgerSnapshot(asOf: LogicalTime(0), returned: [], pending: [])
}
