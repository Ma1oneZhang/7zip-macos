import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private weak var coordinator: AppCoordinator?
    private var pendingURLs: [URL] = []

    func application(_ application: NSApplication, open urls: [URL]) {
        deliver(urls)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }

    // Each window owns a live archive model that cannot be serialized; do not let
    // macOS restore stale/blank window shells across launches.
    func applicationShouldSaveSecureApplicationState(_ app: NSApplication) -> Bool {
        false
    }

    func applicationShouldRestoreSecureApplicationState(_ app: NSApplication) -> Bool {
        false
    }

    func connect(coordinator: AppCoordinator) {
        self.coordinator = coordinator
        let urls = pendingURLs
        pendingURLs = []
        if !urls.isEmpty {
            deliver(urls)
        }
    }

    private func deliver(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        if let coordinator {
            Task { @MainActor in
                coordinator.receiveOpenURLs(urls)
            }
        } else {
            pendingURLs.append(contentsOf: urls)
        }
    }
}
