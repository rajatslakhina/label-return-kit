import Foundation

/// Whether a risk promise still holds once the outstanding labels are counted.
///
/// Three arms rather than two, and the third is the one that earns the type. A certificate whose
/// budget falls inside the interval is neither kept nor broken — it is unsupported, and an audit
/// that had to pick one of the other two arms would have to pick the flattering one to stay
/// truthful, or the alarming one to stay safe. Neither is the finding. The finding is that nobody
/// knows yet, and how much more waiting would settle it.
public enum ReauditVerdict: Sendable, Hashable, CustomStringConvertible {
    /// Even if every outstanding label came back a loss, the budget holds.
    case holds(margin: Double)

    /// Even if every outstanding label came back clean, the budget is already broken.
    case withdrawn(lower: Double, alpha: Double)

    /// The budget sits inside the interval. ``unobservedShare`` is what is still unmeasured.
    case undetermined(lower: Double, upper: Double, alpha: Double, unobservedShare: Double)

    public var isSettled: Bool {
        switch self {
        case .holds, .withdrawn:
            return true
        case .undetermined:
            return false
        }
    }

    public var description: String {
        switch self {
        case .holds(let margin):
            return "holds with \(Formatting.number(margin, places: 4)) to spare"
        case .withdrawn(let lower, let alpha):
            return "withdrawn — floor \(Formatting.number(lower, places: 4)) already exceeds "
                + "\(Formatting.number(alpha, places: 4))"
        case .undetermined(let lower, let upper, let alpha, let unobservedShare):
            return "undetermined — \(Formatting.number(alpha, places: 4)) sits inside ["
                + "\(Formatting.number(lower, places: 4)), \(Formatting.number(upper, places: 4))], "
                + "\(Formatting.percent(unobservedShare)) of the population unobserved"
        }
    }

    /// Re-audit a budget against a reading. The comparison is against the interval rather than the
    /// point estimate on purpose: a point estimate that rests on missing-at-random cannot settle a
    /// question about the labels that are missing.
    public static func reaudit(_ risk: CorrectedRisk, alpha: Double) -> ReauditVerdict {
        if risk.upper <= alpha {
            return .holds(margin: alpha - risk.upper)
        }
        if risk.lower > alpha {
            return .withdrawn(lower: risk.lower, alpha: alpha)
        }
        return .undetermined(
            lower: risk.lower,
            upper: risk.upper,
            alpha: alpha,
            unobservedShare: risk.unobservedShare
        )
    }
}
