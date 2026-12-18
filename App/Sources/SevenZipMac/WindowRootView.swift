import SwiftUI
import AppKit

/// Root view of a single window. Each window owns its own `AppModel`, so archives
/// opened in different windows are fully independent.
struct WindowRootView: View {
    @EnvironmentObject var coordinator: AppCoordinator
    @StateObject private var model = AppModel()

    var body: some View {
        ContentView()
            .environmentObject(model)
            .focusedSceneObject(model)
            .background(WindowAccessor(title: model.archiveURL?.lastPathComponent ?? "SevenZip") { window in
                guard let window else { return }
                coordinator.register(window: window, model: model)
            })
    }
}

/// Reports the NSWindow hosting this SwiftUI view and keeps its title in sync
/// with the archive open in this window.
private struct WindowAccessor: NSViewRepresentable {
    let title: String
    let onWindow: (NSWindow?) -> Void

    final class Coordinator {
        weak var registeredWindow: NSWindow?
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let coordinator = context.coordinator
        let title = title
        let onWindow = onWindow
        DispatchQueue.main.async {
            Self.configure(window: view.window, title: title, coordinator: coordinator, onWindow: onWindow)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if let window = nsView.window {
            Self.configure(window: window, title: title, coordinator: context.coordinator, onWindow: onWindow)
        } else {
            let coordinator = context.coordinator
            let title = title
            let onWindow = onWindow
            DispatchQueue.main.async {
                Self.configure(window: nsView.window, title: title, coordinator: coordinator, onWindow: onWindow)
            }
        }
    }

    private static func configure(
        window: NSWindow?,
        title: String,
        coordinator: Coordinator,
        onWindow: (NSWindow?) -> Void
    ) {
        guard let window else { return }
        window.isRestorable = false
        if window.title != title {
            window.title = title
        }
        if coordinator.registeredWindow !== window {
            coordinator.registeredWindow = window
            onWindow(window)
        }
    }
}
