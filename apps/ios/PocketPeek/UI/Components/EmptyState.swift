import SwiftUI

/// A calm placeholder for an empty list or a missing item: icon, title, a line of help and one optional action.
struct EmptyState: View {
    private let systemImage: String
    private let title: String
    private let message: String?
    private let actionTitle: String?
    private let action: (() -> Void)?

    init(systemImage: String, title: String, message: String? = nil,
         actionTitle: String? = nil, action: (() -> Void)? = nil) {
        self.systemImage = systemImage
        self.title = title
        self.message = message
        self.actionTitle = actionTitle
        self.action = action
    }

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 24, weight: .regular))
                .foregroundStyle(PP.Color.forest)
                .frame(width: 60, height: 60)
                .background(PP.Color.mintSoft, in: Circle())
                .accessibilityHidden(true)
            Text(title).ppText(.sectionHeading).multilineTextAlignment(.center)
            if let message {
                Text(message).ppText(.secondary).multilineTextAlignment(.center)
            }
            if let actionTitle, let action {
                TextButton(actionTitle, action: action)
            }
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity)
    }
}

#Preview {
    EmptyState(systemImage: "tray", title: "Nothing here yet",
               message: "Entries you add this month show up here.", actionTitle: "Add an entry") {}
        .background(PP.Color.paper)
}
