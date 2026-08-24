import Foundation

/// The part of the traffic an admission came from.
///
/// Regions exist so the audit can ask whether labels are coming back evenly. A return process that
/// favours one region re-censors the sample the exploration was paid for, and there is no way to
/// notice that from a single pooled return rate.
public struct RegionKey: Sendable, Hashable, CustomStringConvertible, ExpressibleByStringLiteral {
    public let name: String

    public init(_ name: String) {
        self.name = name
    }

    public init(stringLiteral value: String) {
        self.init(value)
    }

    public var description: String {
        name
    }
}
