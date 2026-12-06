import SwiftUI

/// The small uppercase mono label used above figures and beside row values ("LEFT THIS MONTH").
struct MonoLabel: View {
    private let text: String
    private let color: Color

    init(_ text: String, color: Color = PP.Color.muted) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text).ppText(.monoLabel, color: color)
    }
}

#Preview {
    VStack(alignment: .leading, spacing: 12) {
        MonoLabel("Left this month")
        MonoLabel("December 2026")
        MonoLabel("ဒီလ ကျန်ငွေ")
    }
    .padding(20)
    .background(PP.Color.paper)
}
