import Foundation

/// Fixed-precision rendering, so that every figure this package prints is reproducible across runs
/// and machines and can be asserted on by a test rather than eyeballed.
enum Formatting {
    static func number(_ value: Double, places: Int) -> String {
        String(format: "%.\(places)f", value)
    }

    static func percent(_ value: Double) -> String {
        "\(number(value * 100, places: 2))%"
    }
}
