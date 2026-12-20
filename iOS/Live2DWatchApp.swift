import SwiftUI

@main
struct Live2DWatchApp: App {
    @StateObject private var store = ModelStore.shared
    @StateObject private var sync = WatchSyncManager.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environmentObject(sync)
                .preferredColorScheme(.dark)
        }
    }
}
