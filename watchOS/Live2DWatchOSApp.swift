import SwiftUI

@main
struct Live2DWatchOSApp: App {
    @StateObject private var store = ModelStore.shared
    @StateObject private var sync = WatchSyncManager.shared

    var body: some Scene {
        WindowGroup {
            WatchStageView()
                .environmentObject(store)
                .environmentObject(sync)
        }
    }
}
