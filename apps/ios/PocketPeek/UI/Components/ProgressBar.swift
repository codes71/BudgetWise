import SwiftUI

/// The 8pt budget bar: Sage fill on a Paper deep track, Clay when over. Safe with zero, negative and NaN input.
struct ProgressBar: View {
    private let fraction: Double
    private let over: Bool

    /// - Parameters:
    ///   - value: the share used, where 1 is the whole. Clamped to 0...1.
    ///   - over: draws the fill in Clay. Defaults to `value > 1`.
    init(value: Double, over: Bool? = nil) {
        let safe = value.isFinite ? value : 0
        fraction = min(max(safe, 0), 1)
        self.over = over ?? (safe > 1)
    }

    /// Spending against a limit. A zero limit with any spending is a full Clay bar; with none it is empty.
    init(spent: Int64, limit: Int64) {
        if limit <= 0 {
            self.init(value: spent > 0 ? 1 : 0, over: spent > 0)
        } else {
            self.init(value: Double(max(spent, 0)) / Double(limit), over: spent > limit)
        }
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(PP.Color.paperDeep)
                if fraction > 0 {
                    Capsule().fill(over ? PP.Color.clay : PP.Color.sage)
                        .frame(width: max(8, proxy.size.width * fraction))
                }
            }
        }
        .frame(height: 8)
        .accessibilityElement()
        .accessibilityValue(Text("\(Int((fraction * 100).rounded())) %"))
    }
}

#Preview {
    VStack(spacing: 16) {
        ProgressBar(value: 0.67)
        ProgressBar(value: 0)
        ProgressBar(value: .nan)
        ProgressBar(spent: 120, limit: 100)
        ProgressBar(spent: 5, limit: 0)
        ProgressBar(spent: 9_007_199_254_740_991, limit: 1)
    }
    .padding(20)
    .background(PP.Color.paper)
}
