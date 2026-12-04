import OSLog
import SwiftUI

@main
struct PocketPeekApp: App {
    @UIApplicationDelegateAdaptor(PocketPeekAppDelegate.self) private var appDelegate

    init() {
        PP.Font.registerBundledFonts()
    }

    var body: some Scene {
        WindowGroup { BootstrapView() }
    }
}

private final class PocketPeekAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        VoiceModelStore.handleBackgroundEvents(identifier: identifier, completionHandler: completionHandler)
    }
}

/// Creates the app's services once, then hands them to `AppRoot` (see `UI/AppRoot.swift`).
private struct BootstrapView: View {
    @State private var store: AppStore?
    @State private var failure: String?

    var body: some View {
        Group {
            if let store {
                AppRoot().environmentObject(store)
            } else if let failure {
                EmptyState(systemImage: "externaldrive.badge.exclamationmark",
                           title: "Pocket Peek could not open", message: failure)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .ppScreenBackground()
                    .preferredColorScheme(.light)
            } else {
                LaunchView().preferredColorScheme(.light)
            }
        }
        .task {
            guard store == nil, failure == nil else { return }
            do {
                let services = try AppStore()
                store = services
                await services.start()
            } catch {
                Logger().error("Could not initialize local services.")
                failure = error.localizedDescription
            }
        }
    }
}
