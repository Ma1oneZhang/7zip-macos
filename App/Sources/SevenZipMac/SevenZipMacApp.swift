import SwiftUI
import AppKit

@main
struct SevenZipMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var coordinator = AppCoordinator()

    var body: some Scene {
        WindowGroup {
            WindowRootView()
                .environmentObject(coordinator)
                .onAppear {
                    appDelegate.connect(coordinator: coordinator)
                }
        }
        .defaultSize(width: 1120, height: 720)
        .windowResizability(.contentMinSize)
        .commands {
            AppCommands()
        }
    }
}

struct AppCommands: Commands {
    @FocusedObject private var model: AppModel?

    var body: some Commands {
        // The default "New Window" (⌘N) and "Close" (⌘W) items from SwiftUI stay in place.
        CommandGroup(after: .newItem) {
            Button("New Archive…") {
                model?.chooseSourcesAndPresentNewArchive()
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])
            .disabled(model == nil)

            Button("Open Archive…") {
                model?.showOpenPanel()
            }
            .keyboardShortcut("o", modifiers: .command)
            .disabled(model == nil)

            Divider()

            Button("Close Archive") {
                model?.closeArchive()
            }
            .keyboardShortcut("w", modifiers: [.command, .shift])
            .disabled(model?.archiveURL == nil)
        }

        CommandMenu("Archive") {
            Button("Add Files…") {
                model?.chooseFilesToAdd()
            }
            .keyboardShortcut("a", modifiers: [.command, .shift])
            .disabled(model?.archiveURL == nil)

            Divider()

            Button("Extract…") {
                model?.presentExtractSheet()
            }
            .keyboardShortcut("e", modifiers: .command)
            .disabled(model?.archiveURL == nil)

            Button("Extract Here") {
                model?.extractHere()
            }
            .keyboardShortcut("e", modifiers: [.command, .shift])
            .disabled(model?.archiveURL == nil)

            Divider()

            Button("Test Archive") {
                model?.testArchive()
            }
            .keyboardShortcut("t", modifiers: .command)
            .disabled(model?.archiveURL == nil)

            Button("Archive Info") {
                model?.showInfoSheet = true
            }
            .keyboardShortcut("i", modifiers: .command)
            .disabled(model?.archiveURL == nil)

            Divider()

            Button("Delete Selected…") {
                model?.confirmDeleteSelected()
            }
            .disabled(!(model?.archiveURL != nil && model?.selection.isEmpty == false))
        }

        CommandMenu("Navigate") {
            Button("Back") {
                model?.goBack()
            }
            .keyboardShortcut("[", modifiers: .command)
            .disabled(!(model?.canGoBack ?? false))

            Button("Forward") {
                model?.goForward()
            }
            .keyboardShortcut("]", modifiers: .command)
            .disabled(!(model?.canGoForward ?? false))

            Button("Enclosing Folder") {
                model?.goUp()
            }
            .keyboardShortcut(.upArrow, modifiers: .command)
            .disabled(!(model?.canGoUp ?? false))
        }
    }
}
