import OSLog
import SwiftUI

@main
struct PocketPeekApp: App {
    @UIApplicationDelegateAdaptor(PocketPeekAppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup { BlankWindow() }
    }
}

private final class PocketPeekAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        VoiceModelStore.handleBackgroundEvents(identifier: identifier, completionHandler: completionHandler)
    }
}

private struct BlankWindow: View {
    @State private var store: AppStore?

    var body: some View {
        Group {
            if let store {
                ServiceWindow(store: store)
            } else {
                Color.clear
            }
        }
        .task {
            guard store == nil else { return }
            do {
                let services = try AppStore()
                store = services
                await services.start()
            } catch {
                Logger().error("Could not initialize local services.")
            }
        }
    }
}

private struct ServiceWindow: View {
    @ObservedObject var store: AppStore
    @Environment(\.scenePhase) private var scenePhase
    #if DEBUG
    @State private var checkedDownloadArgument = false
    #endif

    var body: some View {
        Color.clear
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await store.sync(automatic: true) } }
            }
            #if DEBUG
            .onChange(of: store.ready && scenePhase == .active, initial: true) { _, ready in
                guard ready, !checkedDownloadArgument, !store.isDemo else { return }
                checkedDownloadArgument = true
                if ProcessInfo.processInfo.arguments.contains("-download-voice-models") {
                    store.voice.downloadModels()
                }
            }
            #endif
            .task(id: store.session?.user.id) {
                guard store.session != nil else { return }
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(45)) }
                    catch { return }
                    await store.sync(automatic: true)
                }
            }
    }
}
