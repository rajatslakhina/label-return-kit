import Foundation

/// When something happened, counted in ticks rather than read off a clock.
///
/// A wall clock would make every figure in this package a function of the machine that produced it,
/// and the one thing a delayed-label audit must be able to do is replay. A tick is whatever unit the
/// caller's verification loop advances by — an hour, a batch, a deploy — and the package never needs
/// to know which, because it only ever compares two of them.
public struct LogicalTime: Sendable, Hashable, Comparable, CustomStringConvertible {
    public let tick: Int

    public init(_ tick: Int) {
        self.tick = tick
    }

    public static func < (lhs: LogicalTime, rhs: LogicalTime) -> Bool {
        lhs.tick < rhs.tick
    }

    public var description: String {
        "t\(tick)"
    }
}
