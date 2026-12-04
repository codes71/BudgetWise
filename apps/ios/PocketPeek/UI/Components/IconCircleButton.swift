import SwiftUI

/// The 44pt white round button with a Line border and a Forest icon: back, close, gear, search and the like.
struct IconCircleButton: View {
    /// The icons the design uses, as SF Symbols.
    enum Icon: String {
        case back = "chevron.left"
        case close = "xmark"
        case gear = "gearshape"
        case search = "magnifyingglass"
        case camera = "camera"
        case microphone = "mic"
        case calendar = "calendar"
        case edit = "pencil"
        case trash = "trash"
        case more = "ellipsis"
        case plus = "plus"
        case check = "checkmark"
        case photo = "photo"
        case flash = "bolt"
    }

    @Environment(\.isEnabled) private var enabled
    private let systemImage: String
    private let label: String
    private let action: () -> Void

    /// - Parameter label: the VoiceOver name. Required: the button shows no text.
    init(_ icon: Icon, label: String, action: @escaping () -> Void) {
        self.init(systemImage: icon.rawValue, label: label, action: action)
    }

    init(systemImage: String, label: String, action: @escaping () -> Void) {
        self.systemImage = systemImage
        self.label = label
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(enabled ? PP.Color.forest : PP.Color.muted)
                .frame(width: PP.Size.touch, height: PP.Size.touch)
                .background(PP.Color.card, in: Circle())
                .overlay { Circle().strokeBorder(PP.Color.line, lineWidth: 1) }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityShowsLargeContentViewer { Label(label, systemImage: systemImage) }
    }
}

#Preview {
    HStack(spacing: 8) {
        IconCircleButton(.back, label: "Back") {}
        IconCircleButton(.close, label: "Close") {}
        IconCircleButton(.gear, label: "Settings") {}
        IconCircleButton(.search, label: "Search") {}
        IconCircleButton(.camera, label: "Scan a receipt") {}
        IconCircleButton(.microphone, label: "Say it") {}
    }
    .padding(20)
    .background(PP.Color.paper)
}
