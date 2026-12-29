import SwiftUI

@main
struct CarbonTrackApp: App {
    @UIApplicationDelegateAdaptor(CarbonAppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var store = CarbonTrackStore()

    var body: some Scene {
        WindowGroup {
            RootShellView(store: store)
                .onAppear {
                    CarbonAppearanceController.apply(store.appearanceMode, animated: false)
                    store.bleHeartRate.startListening()
                }
                .onChange(of: store.appearanceMode) { _, newMode in
                    CarbonAppearanceController.apply(newMode, animated: true)
                }
                .onChange(of: scenePhase) { _, phase in
                    switch phase {
                    case .active:
                        store.bleHeartRate.startListening()
                    case .background:
                        store.bleHeartRate.stopListening()
                    case .inactive:
                        break
                    @unknown default:
                        break
                    }
                }
                .task(id: scenePhase) {
                    if scenePhase == .active {
                        CarbonAppearanceController.apply(store.appearanceMode, animated: false)
                    }
                    guard scenePhase == .active, store.isConnectedToGarminCN else { return }
                    // Immediately sync on launch or when switching back from Garmin Connect App (>10s gap)
                    if store.snapshot.isDemoData || Date().timeIntervalSince(store.snapshot.lastUpdated) > 10 {
                        await store.syncNow(silent: true)
                    }
                    // Keep cloud telemetry fresh every 60s while app stays open in foreground
                    while !Task.isCancelled && scenePhase == .active && store.isConnectedToGarminCN {
                        try? await Task.sleep(for: .seconds(60))
                        guard !Task.isCancelled, scenePhase == .active, store.isConnectedToGarminCN else { break }
                        await store.syncNow(silent: true)
                    }
                }
        }
    }
}
