import Foundation
import WatchConnectivity

@MainActor
public final class WatchSyncManager: NSObject, ObservableObject {
    public static let shared = WatchSyncManager()

    @Published public var isSupported: Bool = WCSession.isSupported()
    @Published public var isReachable: Bool = false
    @Published public var statusMessage: String = ""
    @Published public var isTransferring: Bool = false

    private override init() {
        super.init()
        if WCSession.isSupported() {
            let session = WCSession.default
            session.delegate = self
            session.activate()
        }
    }

    public func sendModelToWatch(_ model: ImportedLive2DModel) async {
        guard WCSession.isSupported() else {
            statusMessage = "WatchConnectivity is not supported on this device."
            return
        }
        let session = WCSession.default
        guard session.activationState == .activated else {
            statusMessage = "Apple Watch session is not active yet."
            return
        }
        #if os(iOS)
        guard session.isPaired else {
            statusMessage = "No Apple Watch paired."
            return
        }
        #endif

        isTransferring = true
        statusMessage = "Optimizing \(model.name) for Watch..."
        do {
            let zipURL = try await ModelStore.shared.prepareWatchPackage(for: model)
            let metadata: [String: Any] = [
                "type": "live2d_model",
                "name": model.name,
                "sourceURL": model.sourceURL ?? "",
                "licenseNote": model.licenseNote ?? ""
            ]
            session.transferFile(zipURL, metadata: metadata)
            statusMessage = "Queued \(model.name) for Apple Watch."
        } catch {
            statusMessage = "Sync failed: \(error.localizedDescription)"
        }
        isTransferring = false
    }
}

extension WatchSyncManager: WCSessionDelegate {
    nonisolated public func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        Task { @MainActor in
            self.isReachable = session.isReachable
            if let error {
                self.statusMessage = error.localizedDescription
            }
        }
    }

    nonisolated public func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in
            self.isReachable = session.isReachable
        }
    }

    #if os(iOS)
    nonisolated public func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated public func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }
    #endif

    nonisolated public func session(_ session: WCSession, didReceive file: WCSessionFile) {
        let meta = file.metadata ?? [:]
        let name = meta["name"] as? String
        let sourceURL = meta["sourceURL"] as? String
        let licenseNote = meta["licenseNote"] as? String

        // Copy out of WatchConnectivity's temporary directory synchronously before returning
        let fm = FileManager.default
        let copyURL = fm.temporaryDirectory.appendingPathComponent("wc-recv-\(UUID().uuidString).zip")
        do {
            try fm.copyItem(at: file.fileURL, to: copyURL)
        } catch {
            return
        }

        Task { @MainActor in
            self.statusMessage = "Received \(name ?? "model") from iPhone..."
            await ModelStore.shared.importLocalZip(
                url: copyURL,
                customName: name,
                sourceURL: sourceURL,
                licenseNote: licenseNote
            )
            try? FileManager.default.removeItem(at: copyURL)
            self.statusMessage = "Imported \(name ?? "model")!"
        }
    }

    nonisolated public func session(
        _ session: WCSession,
        didFinish fileTransfer: WCSessionFileTransfer,
        error: Error?
    ) {
        let fileURL = fileTransfer.file.fileURL
        try? FileManager.default.removeItem(at: fileURL.deletingLastPathComponent())
        Task { @MainActor in
            if let error {
                self.statusMessage = "Transfer failed: \(error.localizedDescription)"
            } else {
                self.statusMessage = "Sent to Apple Watch!"
            }
        }
    }
}
