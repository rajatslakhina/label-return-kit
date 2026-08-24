import Foundation
import LabelReturnKit

/// Splits a channel's explored refusals into bands by how deep below the gate they sat.
///
/// The band is what makes the return audit worth running on exploration data at all. Depth is a
/// proxy for difficulty, difficulty is a proxy for how long verification takes, and that chain is
/// exactly the mechanism that turns an incomplete set of labels into a biased one. Pooled across all
/// depths, a return rate of seventy percent looks like patience. Split by depth, the same seventy
/// percent can be every shallow label back and none of the deep ones — the labels that were the most
/// expensive to buy and the only reason the band was widened.
public enum DepthBanding: Sendable {
    /// The band a depth falls into, given ascending upper edges.
    ///
    /// A depth at or below the first edge takes the first band; anything past the last edge takes an
    /// open-ended deepest band. Edges are used as given rather than sorted, because silently
    /// reordering a caller's bands would relabel their data without telling them.
    public static func band(forDepth depth: Double, edges: [Double]) -> RegionKey {
        var lower = 0.0
        for (index, edge) in edges.enumerated() {
            if depth <= edge {
                return RegionKey(
                    "depth\(index)(\(format(lower)), \(format(edge))]"
                )
            }
            lower = edge
        }
        return RegionKey("depth\(edges.count)(\(format(lower)), ∞)")
    }

    private static func format(_ value: Double) -> String {
        String(format: "%.4f", value)
    }
}
