import SwiftUI
import SevenZipCore
import AppKit

struct ExtractSheet: View {
    @EnvironmentObject var model: AppModel
    let draft: ExtractDraft

    @State private var destinationPath: String
    @State private var overwrite: OverwriteMode
    @State private var extractSelectedOnly: Bool
    @State private var password: String
    @State private var showInFinder: Bool

    init(draft: ExtractDraft) {
        self.draft = draft
        _destinationPath = State(initialValue: draft.destination.path)
        _overwrite = State(initialValue: draft.overwrite)
        _extractSelectedOnly = State(initialValue: draft.extractSelectedOnly)
        _password = State(initialValue: draft.password)
        _showInFinder = State(initialValue: draft.showInFinder)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header

            VStack(alignment: .leading, spacing: 6) {
                Text("Destination")
                    .font(.callout.weight(.medium))
                HStack(spacing: 6) {
                    TextField("Destination folder", text: $destinationPath)
                        .textFieldStyle(.roundedBorder)
                    Button("Choose…") {
                        chooseDestination()
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("If files already exist")
                    .font(.callout.weight(.medium))
                Picker("If files already exist", selection: $overwrite) {
                    ForEach(OverwriteMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                if overwrite == .overwrite {
                    Label("Existing files in the destination will be overwritten.", systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }

            if !draft.selectedPaths.isEmpty {
                Toggle(isOn: $extractSelectedOnly) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Extract selected items only (\(draft.selectedPaths.count))")
                        Text(selectionPreview)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
            }

            if draft.hasEncryptedContent {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Password")
                        .font(.callout.weight(.medium))
                    SecureField("Leave empty to use the archive's password", text: $password)
                        .textFieldStyle(.roundedBorder)
                }
            }

            Toggle("Show in Finder when finished", isOn: $showInFinder)

            Spacer(minLength: 0)

            HStack {
                Spacer()
                Button("Cancel") {
                    model.extractDraft = nil
                }
                .keyboardShortcut(.cancelAction)
                Button("Extract") {
                    start()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 560)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "square.and.arrow.down")
                .font(.system(size: 24))
                .foregroundStyle(Color.accentColor)
                .frame(width: 40, height: 40)
                .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 2) {
                Text("Extract “\(draft.archiveName)”")
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text("Choose where to extract and how to handle existing files.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    private var selectionPreview: String {
        let preview = draft.selectedPaths.prefix(2).joined(separator: ", ")
        if draft.selectedPaths.count > 2 {
            return preview + " and \(draft.selectedPaths.count - 2) more"
        }
        return preview
    }

    private func chooseDestination() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        let expanded = (destinationPath as NSString).expandingTildeInPath
        if FileManager.default.fileExists(atPath: expanded) {
            panel.directoryURL = URL(fileURLWithPath: expanded, isDirectory: true)
        }
        if panel.runModal() == .OK, let url = panel.url {
            destinationPath = url.path
        }
    }

    private func start() {
        let trimmed = destinationPath.trimmingCharacters(in: .whitespacesAndNewlines)
        var path = (trimmed as NSString).expandingTildeInPath
        if path.isEmpty { path = draft.destination.path }
        let destination = URL(fileURLWithPath: path, isDirectory: true)
        let request = ExtractDraft(
            destination: destination,
            overwrite: overwrite,
            selectedPaths: draft.selectedPaths,
            extractSelectedOnly: extractSelectedOnly && !draft.selectedPaths.isEmpty,
            password: password,
            showInFinder: showInFinder,
            archiveName: draft.archiveName,
            hasEncryptedContent: draft.hasEncryptedContent
        )
        model.extractDraft = nil
        Task { await model.performExtract(request) }
    }
}
