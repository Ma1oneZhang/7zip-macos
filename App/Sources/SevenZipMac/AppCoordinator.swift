import SwiftUI
import AppKit

/// Coordinates windows for the shared browse window group.
///
/// Each window owns its own `AppModel`, so archives opened in different windows are
/// fully independent. This object keeps a registry of windows/models and routes files
/// opened from outside the app (Finder, `open`, Dock) to the right window, opening a
/// new window when the active one already has an archive.
@MainActor
final class AppCoordinator: ObservableObject {
    private final class WeakWindow {
        weak var window: NSWindow?
        init(_ window: NSWindow) { self.window = window }
    }

    private struct Registration {
        let weakWindow: WeakWindow
        let model: AppModel
        let registeredAt: Date
    }

    private var registrations: [Registration] = []
    private var pendingURLs: [URL] = []
    private var windowRequestInFlight = false
    private var hasReceivedExternalOpen = false
    private var didScheduleLaunchCleanup = false

    // MARK: Window registration

    func register(window: NSWindow, model: AppModel) {
        prune()
        if registrations.contains(where: { $0.weakWindow.window === window && $0.model === model }) {
            return
        }
        registrations.removeAll { $0.weakWindow.window === window || $0.model === model }
        registrations.append(Registration(weakWindow: WeakWindow(window), model: model, registeredAt: Date()))

        if !didScheduleLaunchCleanup {
            didScheduleLaunchCleanup = true
            // Safety net: when launched by opening files, macOS/SwiftUI may create
            // extra blank window shells in the first moments. Clean them up once
            // launch has settled.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                self?.cleanupRedundantLaunchWindows()
            }
        }

        windowRequestInFlight = false
        assignPending(to: model)
        requestWindowForPendingIfNeeded()
    }

    private func prune() {
        registrations.removeAll { $0.weakWindow.window == nil }
    }

    private func model(for window: NSWindow?) -> AppModel? {
        guard let window else { return nil }
        prune()
        return registrations.first { $0.weakWindow.window === window }?.model
    }

    // MARK: Opening windows and files

    /// Asks SwiftUI's built-in "New Window" menu item to open another window of the scene.
    @discardableResult
    static func triggerNewWindowMenuItem() -> Bool {
        guard let mainMenu = NSApp.mainMenu else { return false }
        for topItem in mainMenu.items {
            guard let submenu = topItem.submenu else { continue }
            for item in submenu.items {
                let isNewWindow = item.title == "New Window"
                    || (item.keyEquivalent == "n" && item.keyEquivalentModifierMask == [.command])
                guard isNewWindow, let action = item.action else { continue }
                if NSApp.sendAction(action, to: item.target, from: item) {
                    return true
                }
                if let target = item.target, target.responds(to: action) {
                    _ = target.perform(action, with: item)
                    return true
                }
            }
        }
        return false
    }

    /// Called by `AppDelegate` when macOS asks the app to open files.
    func receiveOpenURLs(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        prune()

        // No window registered yet (app is launching): the first window will take them.
        if registrations.isEmpty {
            pendingURLs.append(contentsOf: urls)
            return
        }

        var remaining = urls
        var activeModel = model(for: NSApp.keyWindow)
            ?? model(for: NSApp.mainWindow)
            ?? registrations.first?.model

        // When the app is launched by opening a file, macOS/SwiftUI may create extra
        // blank windows before the file reaches the delegate. Keep one blank window
        // and close the redundant ones so only the archive window remains.
        if !hasReceivedExternalOpen {
            let blanks = registrations.filter { $0.model.archiveURL == nil && !$0.model.isLoadingArchive }
            if blanks.count > 1 {
                let keeper = frontmost(in: blanks) ?? blanks[0]
                for reg in blanks where reg.model !== keeper.model {
                    reg.weakWindow.window?.close()
                }
                registrations.removeAll { reg in
                    blanks.contains { $0.model === reg.model } && reg.model !== keeper.model
                }
                activeModel = keeper.model
            }
        }
        hasReceivedExternalOpen = true

        // Hand each opened file to an existing blank window (the active one first),
        // and open new windows only for files that are left over.
        var assignments: [(model: AppModel, url: URL)] = []
        var usedModels = Set<ObjectIdentifier>()

        if let activeModel, let first = remaining.first,
           activeModel.archiveURL == nil, !activeModel.isLoadingArchive {
            assignments.append((activeModel, first))
            usedModels.insert(ObjectIdentifier(activeModel))
            remaining.removeFirst()
        }

        for reg in registrations where !remaining.isEmpty {
            let candidate = reg.model
            guard candidate.archiveURL == nil, !candidate.isLoadingArchive,
                  !usedModels.contains(ObjectIdentifier(candidate)) else { continue }
            usedModels.insert(ObjectIdentifier(candidate))
            assignments.append((candidate, remaining.removeFirst()))
        }

        for assignment in assignments {
            assignment.model.handleOpenURL(assignment.url)
        }

        if !remaining.isEmpty {
            pendingURLs.append(contentsOf: remaining)
            requestWindowForPendingIfNeeded()
        }
    }

    // MARK: Pending URL hand-off

    private func assignPending(to model: AppModel) {
        guard model.archiveURL == nil, !model.isLoadingArchive, !pendingURLs.isEmpty else { return }
        let url = pendingURLs.removeFirst()
        model.handleOpenURL(url)
    }

    private func requestWindowForPendingIfNeeded() {
        guard !pendingURLs.isEmpty, !windowRequestInFlight else { return }
        windowRequestInFlight = true
        if !Self.triggerNewWindowMenuItem() {
            windowRequestInFlight = false
        }
    }

    // MARK: Launch cleanup

    private func frontmost(in regs: [Registration]) -> Registration? {
        let ordered = NSApp.orderedWindows
        return regs.first { reg in ordered.contains { $0 === reg.weakWindow.window } }
    }

    private func cleanupRedundantLaunchWindows() {
        prune()
        let now = Date()
        // Only windows created in the initial launch burst are candidates.
        let launchRegs = registrations.filter { now.timeIntervalSince($0.registeredAt) < 3.0 }
        guard launchRegs.count > 1 else { return }

        let activeRegs = launchRegs.filter { $0.model.archiveURL != nil || $0.model.isLoadingArchive }
        let blankRegs = launchRegs.filter { $0.model.archiveURL == nil && !$0.model.isLoadingArchive }

        if !activeRegs.isEmpty {
            // File(s) opened at launch: any remaining blank shell from the burst is redundant.
            for reg in blankRegs {
                reg.weakWindow.window?.close()
            }
            let toRemove = Set(blankRegs.map { ObjectIdentifier($0.model) })
            registrations.removeAll { toRemove.contains(ObjectIdentifier($0.model)) }
        } else if blankRegs.count > 1 {
            // Plain launch produced duplicate blank shells: keep one.
            let keeper = frontmost(in: blankRegs) ?? blankRegs[0]
            for reg in blankRegs where reg.model !== keeper.model {
                reg.weakWindow.window?.close()
            }
            registrations.removeAll { reg in
                blankRegs.contains { $0.model === reg.model } && reg.model !== keeper.model
            }
        }
    }
}
