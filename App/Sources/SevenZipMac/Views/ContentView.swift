import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject var model: AppModel
    @State private var dropTargeted = false

    var body: some View {
        ZStack {
            if model.archiveURL != nil, model.listing != nil {
                ArchiveBrowserView()
            } else {
                WelcomeView()
            }

            if model.isLoadingArchive {
                loadingOverlay
            }

            if let job = model.activeJob {
                JobOverlayView(state: job)
            }
        }
        .frame(minWidth: 900, minHeight: 560)
        .background(Color(nsColor: .windowBackgroundColor))
        .toolbar { toolbarContent }
        .overlay(dropHighlight)
        .onDrop(of: [UTType.fileURL.identifier], isTargeted: $dropTargeted) { providers in
            handleDrop(providers)
        }
        .sheet(item: $model.passwordRequest) { request in
            PasswordSheet(request: request).environmentObject(model)
        }
        .sheet(item: $model.extractDraft) { draft in
            ExtractSheet(draft: draft).environmentObject(model)
        }
        .sheet(item: $model.newArchiveDraft) { draft in
            NewArchiveSheet(draft: draft).environmentObject(model)
        }
        .sheet(isPresented: $model.showInfoSheet) {
            ArchiveInfoSheet().environmentObject(model)
        }
        .alert(item: $model.alertInfo) { info in
            makeAlert(info)
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                model.showOpenPanel()
            } label: {
                Label("Open", systemImage: "folder")
            }
            .help("Open an archive (⌘O)")

            Button {
                model.chooseSourcesAndPresentNewArchive()
            } label: {
                Label("New Archive", systemImage: "doc.badge.plus")
            }
            .help("Create a new archive (⌘N)")

            if model.archiveURL != nil {
                Button {
                    model.presentExtractSheet()
                } label: {
                    Label("Extract", systemImage: "square.and.arrow.down")
                }
                .help("Extract files (⌘E)")

                Button {
                    model.chooseFilesToAdd()
                } label: {
                    Label("Add Files", systemImage: "plus")
                }
                .help("Add files to this archive (⇧⌘A)")

                Button {
                    model.testArchive()
                } label: {
                    Label("Test", systemImage: "checkmark.seal")
                }
                .help("Test archive integrity (⌘T)")

                Button {
                    model.showInfoSheet = true
                } label: {
                    Label("Info", systemImage: "info.circle")
                }
                .help("Archive info (⌘I)")
            }
        }
    }

    // MARK: Loading overlay

    private var loadingOverlay: some View {
        ZStack {
            Color.black.opacity(0.12).ignoresSafeArea()
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Opening Archive…").font(.callout)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            .shadow(color: .black.opacity(0.18), radius: 14, y: 5)
        }
    }

    // MARK: Drag & drop

    @ViewBuilder
    private var dropHighlight: some View {
        if dropTargeted {
            ZStack {
                Color.accentColor.opacity(0.08).ignoresSafeArea()
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2.5, dash: [8, 6]))
                    .padding(8)
                VStack(spacing: 8) {
                    Image(systemName: "arrow.down.doc.fill")
                        .font(.system(size: 34))
                        .foregroundStyle(Color.accentColor)
                    Text(dropHint).font(.headline)
                }
                .padding(22)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
            .allowsHitTesting(false)
        }
    }

    private var dropHint: String {
        if model.archiveURL != nil { return "Drop to add files to the archive" }
        return "Drop archives to open, or files to create a new archive"
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        let relevant = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !relevant.isEmpty else { return false }

        let group = DispatchGroup()
        let lock = NSLock()
        var urls: [URL] = []

        for provider in relevant {
            group.enter()
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                defer { group.leave() }
                var resolved: URL?
                if let data = item as? Data {
                    resolved = URL(dataRepresentation: data, relativeTo: nil)
                } else if let url = item as? URL {
                    resolved = url
                } else if let string = item as? String {
                    resolved = URL(string: string)
                }
                if let resolved {
                    lock.lock()
                    if !urls.contains(resolved) { urls.append(resolved) }
                    lock.unlock()
                }
            }
        }

        group.notify(queue: .main) {
            let dropped = urls
            Task { @MainActor in
                model.handleDrop(urls: dropped)
            }
        }
        return true
    }
}
