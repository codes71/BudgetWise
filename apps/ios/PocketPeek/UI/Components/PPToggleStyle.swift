import SwiftUI

/// The app's switch: Forest when on, Paper deep when off, with the label on the left.
struct PPToggleStyle: ToggleStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) {
            configuration.label.frame(maxWidth: .infinity, alignment: .leading)
            Capsule()
                .fill(configuration.isOn ? PP.Color.forest : PP.Color.paperDeep)
                .frame(width: 51, height: 31)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle().fill(.white).frame(width: 27, height: 27).padding(2)
                }
                .opacity(enabled ? 1 : 0.5)
                .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: configuration.isOn)
        }
        .frame(minHeight: PP.Size.touch)
        .contentShape(Rectangle())
        .onTapGesture { configuration.isOn.toggle() }
        // VoiceOver and Switch Control get the system switch behaviour.
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

extension ToggleStyle where Self == PPToggleStyle {
    static var pp: PPToggleStyle { PPToggleStyle() }
}

#Preview {
    struct Demo: View {
        @State private var on = true
        @State private var off = false
        var body: some View {
            PPCard {
                Toggle(isOn: $on) { Text("Myanmar digits").ppText(.body) }.toggleStyle(.pp)
                PPDivider()
                Toggle(isOn: $off) { Text("Month-end reminder").ppText(.body) }.toggleStyle(.pp)
            }
            .padding(16)
            .background(PP.Color.paper)
        }
    }
    return Demo()
}
