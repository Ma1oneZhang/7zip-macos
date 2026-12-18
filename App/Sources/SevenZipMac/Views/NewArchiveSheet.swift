import SwiftUI
import SevenZipCore
import AppKit

struct NewArchiveSheet: View {
    @EnvironmentObject var model: AppModel
    let draft: NewArchiveDraft

    @State private var sources: [URL]
    @State private var archivePath: String
    @State private var pathEdited = false
    @State private var format: CompressionFormat = .sevenZip
    @State private var level: CompressionLevel = .normal
    @State private var method: CompressionMethod = .auto
    @State private var usePassword = false
    @State private var password = ""
    @State private var verifyPassword = ""
    @State private var encryptNames = false
    @State private var zipEncryption: ZipEncryption = .zipCrypto
    @State private var solid = true
    @State private var splitVolume = ""
    @State private var threads = 0
    @State private var errorMessage: String?

    init(draft: NewArchiveDraft) {
        self.draft = draft
        _sources = State(initialValue: draft.sources)
        _archivePath = State(initialValue: draft.archiveURL.path)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            Form {
                Section("Source") {
                    sourceSection
                }
                Section("Archive") {
                    archiveSection
                }
                Section("Encryption") {
                    encryptionSection
                }
            }
            .formStyle(.grouped)
            Divider()
            footer
        }
        .frame(width: 640, height: 660)
        .onChange(of: format) { _, newFormat in
            if !newFormat.availableMethods.contains(method) {
                method = .auto
            }
            if !newFormat.allowsEncryption {
                usePassword = false
            }
            if !newFormat.allowsEncryptFileNames {
                encryptNames = false
            }
            if !pathEdited {
                archivePath = model.suggestedArchiveURL(sources: sources, format: newFormat).path
            }
        }
    }

    // MARK: Header / footer

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "doc.badge.plus")
                .font(.system(size: 24))
                .foregroundStyle(Color.accentColor)
                .frame(width: 40, height: 40)
                .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 2) {
                Text("New Archive")
                    .font(.headline)
                Text("Compress files and folders using the 7-Zip engine.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(18)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            HStack {
                Spacer()
                Button("Cancel") {
                    model.newArchiveDraft = nil
                }
                .keyboardShortcut(.cancelAction)
                Button("Create Archive") {
                    start()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(14)
    }

    // MARK: Sections

    @ViewBuilder
    private var sourceSection: some View {
        ForEach(sources, id: \.self) { url in
            HStack(spacing: 8) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable()
                    .frame(width: 18, height: 18)
                Text(url.lastPathComponent)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Text(url.deletingLastPathComponent().path)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.head)
                    .frame(maxWidth: 220, alignment: .trailing)
                Button {
                    removeSource(url)
                } label: {
                    Image(systemName: "minus.circle")
                }
                .buttonStyle(.plain)
                .help("Remove")
            }
        }
        HStack {
            Button {
                addSources()
            } label: {
                Label("Add Files or Folders…", systemImage: "plus")
            }
            Spacer()
            Text(sources.count == 1 ? "1 item" : "\(sources.count) items")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var archiveSection: some View {
        LabeledContent("Save As") {
            HStack(spacing: 6) {
                TextField("Archive path", text: Binding(
                    get: { archivePath },
                    set: { archivePath = $0; pathEdited = true }
                ))
                .textFieldStyle(.roundedBorder)
                Button("Choose…") {
                    chooseArchivePath()
                }
            }
        }
        if FileManager.default.fileExists(atPath: archivePath) {
            Label("An existing file at this path will be replaced.", systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.orange)
        }
        Picker("Format", selection: $format) {
            ForEach(CompressionFormat.allCases) { item in
                Text(item.displayName).tag(item)
            }
        }
        if isSingleFileStreamFormat {
            Text("\(format.displayName) compresses a single file. Use 7z, ZIP or TAR for folders or multiple items.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        Picker("Compression level", selection: $level) {
            ForEach(CompressionLevel.allCases) { item in
                Text(item.displayName).tag(item)
            }
        }
        if format.allowsMethodChoice {
            Picker("Method", selection: $method) {
                ForEach(format.availableMethods) { item in
                    Text(item.displayName).tag(item)
                }
            }
        }
        if format.allowsSolid {
            Toggle("Solid archive (better compression, slower updates)", isOn: $solid)
        }
        Picker("Split into volumes", selection: $splitVolume) {
            Text("None").tag("")
            Text("10 MB").tag("10m")
            Text("100 MB").tag("100m")
            Text("700 MB (CD)").tag("700m")
            Text("1 GB").tag("1g")
            Text("4 GB").tag("4g")
        }
        Picker("CPU threads", selection: $threads) {
            Text("Automatic").tag(0)
            ForEach([1, 2, 4, 8, 12, 16], id: \.self) { count in
                Text("\(count)").tag(count)
            }
        }
    }

    @ViewBuilder
    private var encryptionSection: some View {
        if format.allowsEncryption {
            Toggle("Password protect", isOn: $usePassword)
            if usePassword {
                SecureField("Password", text: $password)
                SecureField("Verify password", text: $verifyPassword)
                if format.allowsEncryptFileNames {
                    Toggle("Encrypt file names", isOn: $encryptNames)
                }
                if format == .zip {
                    Picker("ZIP encryption", selection: $zipEncryption) {
                        ForEach(ZipEncryption.allCases) { item in
                            Text(item.displayName).tag(item)
                        }
                    }
                }
            }
        } else {
            Text("This format does not support password protection.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var isSingleFileStreamFormat: Bool {
        format == .gzip || format == .bzip2 || format == .xz
    }

    // MARK: Actions

    private func addSources() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.message = "Choose files or folders to compress"
        panel.prompt = "Add"
        if panel.runModal() == .OK {
            let existing = Set(sources.map { $0.standardizedFileURL.path })
            for url in panel.urls where !existing.contains(url.standardizedFileURL.path) {
                sources.append(url)
            }
            if !pathEdited, !sources.isEmpty {
                archivePath = model.suggestedArchiveURL(sources: sources, format: format).path
            }
        }
    }

    private func removeSource(_ url: URL) {
        sources.removeAll { $0 == url }
        if !pathEdited, !sources.isEmpty {
            archivePath = model.suggestedArchiveURL(sources: sources, format: format).path
        }
    }

    private func chooseArchivePath() {
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        let currentURL = URL(fileURLWithPath: (archivePath as NSString).expandingTildeInPath)
        panel.nameFieldStringValue = currentURL.lastPathComponent.isEmpty
            ? "Archive.\(format.fileExtension)"
            : currentURL.lastPathComponent
        let parent = currentURL.deletingLastPathComponent()
        if FileManager.default.fileExists(atPath: parent.path) {
            panel.directoryURL = parent
        }
        if panel.runModal() == .OK, var url = panel.url {
            if url.pathExtension.isEmpty {
                url = url.appendingPathExtension(format.fileExtension)
            }
            archivePath = url.path
            pathEdited = true
        }
    }

    private func start() {
        errorMessage = nil
        guard !sources.isEmpty else {
            errorMessage = "Add at least one file or folder."
            return
        }
        let trimmed = archivePath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            errorMessage = "Choose a path for the new archive."
            return
        }
        if isSingleFileStreamFormat {
            if sources.count > 1 {
                errorMessage = "\(format.displayName) can only compress a single file. Choose 7z, ZIP or TAR for multiple items."
                return
            }
            if let first = sources.first, isDirectoryURL(first) {
                errorMessage = "\(format.displayName) can only compress a single file, not a folder. Choose 7z, ZIP or TAR to archive folders."
                return
            }
        }
        var url = URL(fileURLWithPath: (trimmed as NSString).expandingTildeInPath)
        if url.pathExtension.isEmpty {
            url = url.appendingPathExtension(format.fileExtension)
        }
        if usePassword {
            guard !password.isEmpty else {
                errorMessage = "Enter a password or turn off password protection."
                return
            }
            guard password == verifyPassword else {
                errorMessage = "The passwords do not match."
                return
            }
        }

        var options = CreateOptions()
        options.format = format
        options.level = level
        options.method = format.allowsMethodChoice ? method : .auto
        options.password = usePassword && !password.isEmpty ? password : nil
        options.encryptFileNames = format.allowsEncryptFileNames && usePassword && encryptNames
        options.zipEncryption = zipEncryption
        options.solid = format.allowsSolid ? solid : true
        options.splitVolume = splitVolume.isEmpty ? nil : splitVolume
        options.threads = threads == 0 ? nil : threads

        let request = CreateRequest(sources: sources, archiveURL: url, options: options)
        model.newArchiveDraft = nil
        Task { await model.performCreate(request) }
    }
}
