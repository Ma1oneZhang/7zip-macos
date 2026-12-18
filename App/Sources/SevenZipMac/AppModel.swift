import SwiftUI
import AppKit
import UniformTypeIdentifiers
import SevenZipCore

// MARK: - Supporting UI models

struct AlertInfo: Identifiable {
    let id = UUID()
    var title: String
    var message: String
    var showInFinderURL: URL?
}

struct PasswordRequest: Identifiable {
    let id = UUID()
    var title: String
    var message: String
    var isRetry: Bool = false
}

/// Progress state for a running 7-Zip operation, shown as an overlay card.
final class JobState: ObservableObject, Identifiable, @unchecked Sendable {
    let id = UUID()
    let title: String
    @Published var detail: String
    @Published var progress: Double?
    let cancel: () -> Void

    init(title: String, detail: String = "", progress: Double? = nil, cancel: @escaping () -> Void) {
        self.title = title
        self.detail = detail
        self.progress = progress
        self.cancel = cancel
    }
}

struct ExtractDraft: Identifiable {
    let id = UUID()
    var destination: URL
    var overwrite: OverwriteMode
    var selectedPaths: [String]
    var extractSelectedOnly: Bool
    var password: String
    var showInFinder: Bool
    var archiveName: String
    var hasEncryptedContent: Bool
}

struct NewArchiveDraft: Identifiable {
    let id = UUID()
    var sources: [URL]
    var archiveURL: URL
}

struct CreateRequest {
    var sources: [URL]
    var archiveURL: URL
    var options: CreateOptions
}

// MARK: - App model

@MainActor
final class AppModel: ObservableObject {

    // Engine
    @Published private(set) var engineInfo: EngineInfo?
    @Published private(set) var engineMissing = false
    private var engine: SevenZipEngine?

    // Archive browser state
    @Published var archiveURL: URL?
    @Published var listing: ArchiveListing?
    @Published var tree: ArchiveTree?
    @Published var currentPath: String = ""
    @Published var selection: Set<ArchiveNode.ID> = []
    @Published var sortOrder: [KeyPathComparator<ArchiveNode>] = [KeyPathComparator(\ArchiveNode.nameSort)]
    @Published var isLoadingArchive = false
    @Published private(set) var archivePassword: String?

    // Navigation history
    private var backStack: [String] = []
    private var forwardStack: [String] = []

    // Presentation
    @Published var activeJob: JobState?
    @Published var alertInfo: AlertInfo?
    @Published var extractDraft: ExtractDraft?
    @Published var newArchiveDraft: NewArchiveDraft?
    @Published var showInfoSheet = false
    @Published var passwordRequest: PasswordRequest?
    private var passwordContinuation: CheckedContinuation<String?, Never>?

    // Recent archives
    @Published private(set) var recentArchives: [URL] = []
    private static let recentKey = "RecentArchives"
    private static let customEngineKey = "Custom7zzPath"

    init() {
        loadRecent()
        setupEngine()
    }

    // MARK: Engine lifecycle

    func setupEngine() {
        let custom = UserDefaults.standard.string(forKey: Self.customEngineKey)
        guard let url = SevenZipEngine.locate(customPath: custom) else {
            engine = nil
            engineInfo = nil
            engineMissing = true
            return
        }
        let engine = SevenZipEngine(executableURL: url)
        self.engine = engine
        self.engineMissing = false
        self.engineInfo = EngineInfo(executableURL: url, version: nil)
        Task { [weak self] in
            let info = await engine.fetchInfo()
            await MainActor.run {
                self?.engineInfo = info
            }
        }
    }

    func chooseEngineBinary() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = "Choose the 7zz executable"
        panel.prompt = "Use 7zz"
        if panel.runModal() == .OK, let url = panel.url {
            UserDefaults.standard.set(url.path, forKey: Self.customEngineKey)
            setupEngine()
        }
    }

    var engineStatusText: String {
        if engineMissing { return "7-Zip engine (7zz) not found" }
        if let info = engineInfo, info.version != nil {
            return "\(info.displayName) (\(info.sourceDescription))"
        }
        return "Locating 7-Zip engine…"
    }

    private func showEngineMissingAlert() {
        alertInfo = AlertInfo(
            title: "7-Zip Engine Not Found",
            message: "SevenZip needs the 7-Zip command line engine (7zz). Install it with Homebrew (`brew install sevenzip`) or choose a 7zz binary manually."
        )
    }

    // MARK: Derived state

    var canGoBack: Bool { !backStack.isEmpty }
    var canGoForward: Bool { !forwardStack.isEmpty }
    var canGoUp: Bool { !currentPath.isEmpty }

    var breadcrumbs: [(name: String, path: String)] {
        let rootName = archiveURL?.lastPathComponent ?? "Archive"
        var result: [(name: String, path: String)] = [(rootName, "")]
        guard !currentPath.isEmpty else { return result }
        var path = ""
        for component in currentPath.split(separator: "/") {
            path = path.isEmpty ? String(component) : path + "/" + component
            result.append((String(component), path))
        }
        return result
    }

    var hasArchivePassword: Bool {
        archivePassword?.isEmpty == false
    }

    func node(for id: String) -> ArchiveNode? {
        tree?.node(at: id)
    }

    // MARK: Opening archives

    func showOpenPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = "Choose an archive to open"
        panel.prompt = "Open"
        if panel.runModal() == .OK, let url = panel.url {
            Task { await openArchive(url) }
        }
    }

    func handleOpenURL(_ url: URL) {
        Task { await openArchive(url) }
    }

    func openArchive(_ url: URL, knownPassword: String? = nil) async {
        guard let engine else {
            showEngineMissingAlert()
            return
        }
        var password = knownPassword
        var attempts = 0
        isLoadingArchive = true
        defer { isLoadingArchive = false }

        while true {
            do {
                let listing = try await engine.list(archive: url, password: password)
                applyListing(listing, url: url, password: password)
                return
            } catch let failure as SevenZipFailure {
                if failure.isPasswordProblem, attempts < 4 {
                    let hadPassword = password != nil
                    let title = hadPassword ? "Wrong Password" : "Password Required"
                    let message = hadPassword
                        ? "The password was not correct. Try again to open “\(url.lastPathComponent)”."
                        : "“\(url.lastPathComponent)” is encrypted. Enter the password to open it."
                    guard let entered = await promptPassword(title: title, message: message, isRetry: hadPassword) else {
                        return
                    }
                    password = entered
                    attempts += 1
                    continue
                }
                alertInfo = AlertInfo(title: "Cannot Open Archive", message: failure.message)
                return
            } catch {
                alertInfo = AlertInfo(title: "Cannot Open Archive", message: error.localizedDescription)
                return
            }
        }
    }

    private func applyListing(_ listing: ArchiveListing, url: URL, password: String?) {
        archiveURL = url
        self.listing = listing
        tree = ArchiveTree(entries: listing.entries)
        archivePassword = password
        currentPath = ""
        selection = []
        backStack = []
        forwardStack = []
        sortOrder = [KeyPathComparator(\ArchiveNode.nameSort)]
        addRecent(url)
    }

    private func reloadArchive(preservingPath: Bool = true, password: String? = nil) async {
        guard let engine, let url = archiveURL else { return }
        do {
            let listing = try await engine.list(archive: url, password: password ?? archivePassword)
            self.listing = listing
            let newTree = ArchiveTree(entries: listing.entries)
            tree = newTree
            if preservingPath {
                var path = currentPath
                while !path.isEmpty && newTree.node(at: path)?.isDirectory != true {
                    path = parentPath(of: path)
                }
                currentPath = path
            } else {
                currentPath = ""
            }
            selection = selection.filter { newTree.node(at: $0) != nil }
        } catch let failure as SevenZipFailure {
            if failure.isPasswordProblem {
                archivePassword = nil
            }
            alertInfo = AlertInfo(title: "Cannot Reload Archive", message: failure.message)
        } catch {
            alertInfo = AlertInfo(title: "Cannot Reload Archive", message: error.localizedDescription)
        }
    }

    func closeArchive() {
        archiveURL = nil
        listing = nil
        tree = nil
        currentPath = ""
        selection = []
        archivePassword = nil
        backStack = []
        forwardStack = []
        sortOrder = [KeyPathComparator(\ArchiveNode.nameSort)]
    }

    // MARK: Navigation

    private func parentPath(of path: String) -> String {
        guard let slash = path.lastIndex(of: "/") else { return "" }
        return String(path[..<slash])
    }

    func navigate(to path: String) {
        guard path != currentPath else { return }
        backStack.append(currentPath)
        forwardStack.removeAll()
        currentPath = path
        selection = []
    }

    func goBack() {
        guard let previous = backStack.popLast() else { return }
        forwardStack.append(currentPath)
        currentPath = previous
        selection = []
    }

    func goForward() {
        guard let next = forwardStack.popLast() else { return }
        backStack.append(currentPath)
        currentPath = next
        selection = []
    }

    func goUp() {
        guard !currentPath.isEmpty else { return }
        backStack.append(currentPath)
        forwardStack.removeAll()
        currentPath = parentPath(of: currentPath)
        selection = []
    }

    func openNodes(_ ids: Set<String>) {
        guard ids.count == 1, let id = ids.first, let node = node(for: id) else { return }
        if node.isDirectory {
            navigate(to: node.path)
        } else {
            openFile(node)
        }
    }

    /// Extracts a single file to a temp folder and opens it with the default app.
    private func openFile(_ node: ArchiveNode) {
        guard let engine, let archiveURL else { return }
        Task { @MainActor in
            let resolved = await resolvePasswordIfNeeded(
                actionDescription: "Enter the password to open “\(node.name)”."
            )
            guard resolved.proceed else { return }

            let tempDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("SevenZipMac", isDirectory: true)
                .appendingPathComponent(UUID().uuidString, isDirectory: true)
            do {
                try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
            } catch {
                alertInfo = AlertInfo(title: "Could Not Open File", message: error.localizedDescription)
                return
            }

            let job = SevenZipJob()
            let state = JobState(title: "Opening “\(node.name)”", cancel: { job.cancel() })
            activeJob = state
            let options = ExtractOptions(
                destination: tempDir,
                overwrite: .overwrite,
                password: resolved.password,
                items: [node.path]
            )
            do {
                let result = try await engine.extract(archive: archiveURL, options: options, job: job) { update in
                    Self.apply(update, to: state)
                }
                activeJob = nil
                if result.wasCancelled { return }
                if let pw = resolved.password, archivePassword == nil { archivePassword = pw }
                let fileURL = tempDir.appendingPathComponent(node.path)
                if FileManager.default.fileExists(atPath: fileURL.path) {
                    NSWorkspace.shared.open(fileURL)
                } else {
                    alertInfo = AlertInfo(
                        title: "Could Not Open File",
                        message: "The file was extracted, but it could not be found at the expected location."
                    )
                }
            } catch let failure as SevenZipFailure {
                activeJob = nil
                if failure.isCancelled { return }
                if failure.isPasswordProblem {
                    archivePassword = nil
                    alertInfo = AlertInfo(title: "Wrong Password", message: failure.message)
                } else {
                    alertInfo = AlertInfo(title: "Could Not Open File", message: failure.message)
                }
            } catch {
                activeJob = nil
                alertInfo = AlertInfo(title: "Could Not Open File", message: error.localizedDescription)
            }
        }
    }

    // MARK: Password prompting

    func promptPassword(title: String, message: String, isRetry: Bool = false) async -> String? {
        await withCheckedContinuation { continuation in
            passwordContinuation = continuation
            passwordRequest = PasswordRequest(title: title, message: message, isRetry: isRetry)
        }
    }

    func submitPassword(_ password: String) {
        let continuation = passwordContinuation
        passwordContinuation = nil
        passwordRequest = nil
        continuation?.resume(returning: password)
    }

    func cancelPasswordPrompt() {
        let continuation = passwordContinuation
        passwordContinuation = nil
        passwordRequest = nil
        continuation?.resume(returning: nil)
    }

    private func resolvePasswordIfNeeded(actionDescription: String) async -> (proceed: Bool, password: String?) {
        if let password = archivePassword {
            return (true, password)
        }
        guard listing?.hasEncryptedContent == true else {
            return (true, nil)
        }
        guard let entered = await promptPassword(title: "Password Required", message: actionDescription) else {
            return (false, nil)
        }
        return (true, entered)
    }

    // MARK: Extract

    func defaultDestination(for archiveURL: URL) -> URL {
        var base = archiveURL.deletingPathExtension().lastPathComponent
        if base.lowercased().hasSuffix(".tar") {
            base = String(base.dropLast(4))
        }
        if base.isEmpty { base = "Extracted" }
        return archiveURL.deletingLastPathComponent().appendingPathComponent(base, isDirectory: true)
    }

    func presentExtractSheet(selectedPaths: [String]? = nil) {
        guard let archiveURL else { return }
        let paths: [String]
        if let selectedPaths {
            paths = selectedPaths
        } else {
            let nodes = tree?.children(of: currentPath) ?? []
            paths = nodes.filter { selection.contains($0.id) }.map(\.path)
        }
        extractDraft = ExtractDraft(
            destination: defaultDestination(for: archiveURL),
            overwrite: .overwrite,
            selectedPaths: paths,
            extractSelectedOnly: !paths.isEmpty,
            password: "",
            showInFinder: true,
            archiveName: archiveURL.lastPathComponent,
            hasEncryptedContent: listing?.hasEncryptedContent ?? false
        )
    }

    func extractHere() {
        guard let archiveURL else { return }
        let draft = ExtractDraft(
            destination: archiveURL.deletingLastPathComponent(),
            overwrite: .skip,
            selectedPaths: [],
            extractSelectedOnly: false,
            password: "",
            showInFinder: false,
            archiveName: archiveURL.lastPathComponent,
            hasEncryptedContent: listing?.hasEncryptedContent ?? false
        )
        Task { await performExtract(draft) }
    }

    func performExtract(_ draft: ExtractDraft) async {
        guard let engine, let archiveURL else { return }

        var password: String?
        if !draft.password.isEmpty {
            password = draft.password
        } else {
            let resolved = await resolvePasswordIfNeeded(
                actionDescription: "Enter the password to extract “\(archiveURL.lastPathComponent)”."
            )
            guard resolved.proceed else { return }
            password = resolved.password
        }

        let destination = draft.destination
        do {
            try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        } catch {
            alertInfo = AlertInfo(title: "Extraction Failed", message: "Could not create the destination folder:\n\(error.localizedDescription)")
            return
        }

        let items = draft.extractSelectedOnly ? draft.selectedPaths : []
        let options = ExtractOptions(destination: destination, overwrite: draft.overwrite, password: password, items: items)
        let job = SevenZipJob()
        let state = JobState(title: "Extracting “\(archiveURL.lastPathComponent)”", cancel: { job.cancel() })
        activeJob = state

        do {
            let result = try await engine.extract(archive: archiveURL, options: options, job: job) { update in
                Self.apply(update, to: state)
            }
            activeJob = nil
            if result.wasCancelled { return }
            if let password, !password.isEmpty { archivePassword = password }

            if result.exitCode == 1 {
                let warning = SevenZipEngine.cleanedMessage(stdout: result.stdout, stderr: result.stderr, exitCode: result.exitCode)
                alertInfo = AlertInfo(
                    title: "Extracted with Warnings",
                    message: warning.isEmpty ? "Some files could not be extracted." : warning,
                    showInFinderURL: destination
                )
            } else if draft.showInFinder {
                NSWorkspace.shared.open(destination)
            } else {
                alertInfo = AlertInfo(
                    title: "Extraction Complete",
                    message: "Files were extracted to:\n\(destination.path)",
                    showInFinderURL: destination
                )
            }
        } catch let failure as SevenZipFailure {
            activeJob = nil
            if failure.isCancelled { return }
            if failure.isPasswordProblem {
                archivePassword = nil
                alertInfo = AlertInfo(title: "Wrong Password", message: failure.message)
            } else {
                alertInfo = AlertInfo(title: "Extraction Failed", message: failure.message)
            }
        } catch {
            activeJob = nil
            alertInfo = AlertInfo(title: "Extraction Failed", message: error.localizedDescription)
        }
    }

    // MARK: Test

    func testArchive() {
        guard let engine, let archiveURL else { return }
        Task { @MainActor in
            let resolved = await resolvePasswordIfNeeded(
                actionDescription: "Enter the password to test “\(archiveURL.lastPathComponent)”."
            )
            guard resolved.proceed else { return }
            let password = resolved.password

            let job = SevenZipJob()
            let state = JobState(title: "Testing “\(archiveURL.lastPathComponent)”", cancel: { job.cancel() })
            activeJob = state
            do {
                let result = try await engine.test(archive: archiveURL, password: password, job: job) { update in
                    Self.apply(update, to: state)
                }
                activeJob = nil
                if result.wasCancelled { return }
                if let password, archivePassword == nil { archivePassword = password }
                if result.exitCode == 1 {
                    let warning = SevenZipEngine.cleanedMessage(stdout: result.stdout, stderr: result.stderr, exitCode: result.exitCode)
                    alertInfo = AlertInfo(title: "Test Completed with Warnings", message: warning)
                } else {
                    alertInfo = AlertInfo(
                        title: "Test Complete",
                        message: "Everything is Ok.\n\n“\(archiveURL.lastPathComponent)” passed the integrity test."
                    )
                }
            } catch let failure as SevenZipFailure {
                activeJob = nil
                if failure.isCancelled { return }
                if failure.isPasswordProblem {
                    archivePassword = nil
                    alertInfo = AlertInfo(title: "Wrong Password", message: failure.message)
                } else {
                    alertInfo = AlertInfo(title: "Test Failed", message: failure.message)
                }
            } catch {
                activeJob = nil
                alertInfo = AlertInfo(title: "Test Failed", message: error.localizedDescription)
            }
        }
    }

    // MARK: Create archive

    func suggestedArchiveURL(sources: [URL], format: CompressionFormat) -> URL {
        let ext = format.fileExtension
        let directory: URL
        let baseName: String
        if sources.count == 1, let url = sources.first {
            directory = url.deletingLastPathComponent()
            var name = url.lastPathComponent
            if !isDirectoryURL(url) {
                let stripped = (name as NSString).deletingPathExtension
                if !stripped.isEmpty { name = stripped }
            }
            baseName = name
        } else if let first = sources.first {
            directory = first.deletingLastPathComponent()
            baseName = "Archive"
        } else {
            directory = FileManager.default.homeDirectoryForCurrentUser
            baseName = "Archive"
        }
        var candidate = directory.appendingPathComponent("\(baseName).\(ext)")
        var counter = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(baseName) \(counter).\(ext)")
            counter += 1
        }
        return candidate
    }

    func chooseSourcesAndPresentNewArchive() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.message = "Choose files or folders to compress"
        panel.prompt = "Choose"
        if panel.runModal() == .OK, !panel.urls.isEmpty {
            presentNewArchive(sources: panel.urls)
        }
    }

    func presentNewArchive(sources: [URL]) {
        guard !sources.isEmpty else { return }
        let archiveURL = suggestedArchiveURL(sources: sources, format: .sevenZip)
        newArchiveDraft = NewArchiveDraft(sources: sources, archiveURL: archiveURL)
    }

    func performCreate(_ request: CreateRequest) async {
        guard let engine else {
            showEngineMissingAlert()
            return
        }
        let archiveURL = request.archiveURL
        guard !request.sources.isEmpty else {
            alertInfo = AlertInfo(title: "No Files Selected", message: "Add at least one file or folder to compress.")
            return
        }
        let parent = archiveURL.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        } catch {
            alertInfo = AlertInfo(title: "Could Not Create Archive", message: "Could not create the destination folder:\n\(error.localizedDescription)")
            return
        }
        if FileManager.default.fileExists(atPath: archiveURL.path) {
            do {
                try FileManager.default.removeItem(at: archiveURL)
            } catch {
                alertInfo = AlertInfo(title: "Could Not Create Archive", message: "Could not replace the existing file:\n\(error.localizedDescription)")
                return
            }
        }

        let job = SevenZipJob()
        let state = JobState(title: "Creating “\(archiveURL.lastPathComponent)”", cancel: { job.cancel() })
        activeJob = state
        do {
            let result = try await engine.create(
                archive: archiveURL,
                sources: request.sources,
                options: request.options,
                job: job
            ) { update in
                Self.apply(update, to: state)
            }
            activeJob = nil
            if result.wasCancelled {
                try? FileManager.default.removeItem(at: archiveURL)
                return
            }
            let password = request.options.password.flatMap { $0.isEmpty ? nil : $0 }
            if result.exitCode == 1 {
                let warning = SevenZipEngine.cleanedMessage(stdout: result.stdout, stderr: result.stderr, exitCode: result.exitCode)
                await openArchive(archiveURL, knownPassword: password)
                alertInfo = AlertInfo(
                    title: "Archive Created with Warnings",
                    message: warning.isEmpty ? "The archive was created, but some files reported warnings." : warning,
                    showInFinderURL: archiveURL
                )
            } else {
                await openArchive(archiveURL, knownPassword: password)
            }
        } catch let failure as SevenZipFailure {
            activeJob = nil
            try? FileManager.default.removeItem(at: archiveURL)
            if failure.isCancelled { return }
            alertInfo = AlertInfo(title: "Could Not Create Archive", message: failure.message)
        } catch {
            activeJob = nil
            try? FileManager.default.removeItem(at: archiveURL)
            alertInfo = AlertInfo(title: "Could Not Create Archive", message: error.localizedDescription)
        }
    }

    // MARK: Add files

    func chooseFilesToAdd() {
        guard let archiveURL else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.message = "Choose files or folders to add to “\(archiveURL.lastPathComponent)”"
        panel.prompt = "Add"
        if panel.runModal() == .OK, !panel.urls.isEmpty {
            addToCurrentArchive(panel.urls)
        }
    }

    func addToCurrentArchive(_ urls: [URL]) {
        guard let engine, let archiveURL, !urls.isEmpty else { return }
        Task { @MainActor in
            let resolved = await resolvePasswordIfNeeded(
                actionDescription: "Enter the password to modify “\(archiveURL.lastPathComponent)”."
            )
            guard resolved.proceed else { return }
            let password = resolved.password

            let job = SevenZipJob()
            let state = JobState(title: "Adding to “\(archiveURL.lastPathComponent)”", cancel: { job.cancel() })
            activeJob = state
            do {
                let result = try await engine.add(
                    archive: archiveURL,
                    sources: urls,
                    password: password,
                    job: job
                ) { update in
                    Self.apply(update, to: state)
                }
                activeJob = nil
                if result.wasCancelled { return }
                if let password, archivePassword == nil { archivePassword = password }
                await reloadArchive(preservingPath: true, password: password)
                if result.exitCode == 1 {
                    let warning = SevenZipEngine.cleanedMessage(stdout: result.stdout, stderr: result.stderr, exitCode: result.exitCode)
                    alertInfo = AlertInfo(title: "Added with Warnings", message: warning)
                }
            } catch let failure as SevenZipFailure {
                activeJob = nil
                if failure.isCancelled { return }
                if failure.isPasswordProblem {
                    archivePassword = nil
                    alertInfo = AlertInfo(title: "Wrong Password", message: failure.message)
                } else {
                    alertInfo = AlertInfo(title: "Could Not Add Files", message: failure.message)
                }
            } catch {
                activeJob = nil
                alertInfo = AlertInfo(title: "Could Not Add Files", message: error.localizedDescription)
            }
        }
    }

    // MARK: Delete entries

    func confirmDelete(paths: [String]) {
        guard let archiveURL, !paths.isEmpty else { return }
        let description = paths.count == 1 ? "“\(paths[0])”" : "\(paths.count) items"
        let alert = NSAlert()
        alert.messageText = "Delete \(description) from “\(archiveURL.lastPathComponent)”?"
        alert.informativeText = "This modifies the archive on disk and cannot be undone."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Delete")
        if alert.runModal() == .alertSecondButtonReturn {
            Task { await deletePaths(paths) }
        }
    }

    func confirmDeleteSelected() {
        let nodes = tree?.children(of: currentPath) ?? []
        let paths = nodes.filter { selection.contains($0.id) }.map(\.path)
        confirmDelete(paths: paths)
    }

    private func deletePaths(_ paths: [String]) async {
        guard let engine, let archiveURL, !paths.isEmpty else { return }
        let resolved = await resolvePasswordIfNeeded(
            actionDescription: "Enter the password to modify “\(archiveURL.lastPathComponent)”."
        )
        guard resolved.proceed else { return }
        let password = resolved.password

        let job = SevenZipJob()
        let state = JobState(title: "Deleting from “\(archiveURL.lastPathComponent)”", cancel: { job.cancel() })
        activeJob = state
        do {
            let result = try await engine.delete(
                archive: archiveURL,
                paths: paths,
                password: password,
                job: job
            ) { update in
                Self.apply(update, to: state)
            }
            activeJob = nil
            if result.wasCancelled { return }
            if let password, archivePassword == nil { archivePassword = password }
            await reloadArchive(preservingPath: true, password: password)
            if result.exitCode == 1 {
                let warning = SevenZipEngine.cleanedMessage(stdout: result.stdout, stderr: result.stderr, exitCode: result.exitCode)
                alertInfo = AlertInfo(title: "Deleted with Warnings", message: warning)
            }
        } catch let failure as SevenZipFailure {
            activeJob = nil
            if failure.isCancelled { return }
            if failure.isPasswordProblem {
                archivePassword = nil
                alertInfo = AlertInfo(title: "Wrong Password", message: failure.message)
            } else {
                alertInfo = AlertInfo(title: "Could Not Delete Items", message: failure.message)
            }
        } catch {
            activeJob = nil
            alertInfo = AlertInfo(title: "Could Not Delete Items", message: error.localizedDescription)
        }
    }

    // MARK: Drag & drop

    func handleDrop(urls: [URL]) {
        guard !urls.isEmpty else { return }
        let archives = urls.filter { isArchiveLikeURL($0) }
        if urls.count == 1, let url = urls.first, isArchiveLikeURL(url) {
            Task { await openArchive(url) }
        } else if archiveURL != nil, archives.isEmpty {
            addToCurrentArchive(urls)
        } else if archiveURL == nil, archives.isEmpty {
            presentNewArchive(sources: urls)
        } else if let first = archives.first {
            Task { await openArchive(first) }
        }
    }

    // MARK: Recent archives

    private func loadRecent() {
        let paths = UserDefaults.standard.stringArray(forKey: Self.recentKey) ?? []
        recentArchives = paths
            .map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    private func addRecent(_ url: URL) {
        var urls = recentArchives.filter { $0.standardizedFileURL != url.standardizedFileURL }
        urls.insert(url, at: 0)
        if urls.count > 8 { urls = Array(urls.prefix(8)) }
        recentArchives = urls
        UserDefaults.standard.set(urls.map(\.path), forKey: Self.recentKey)
    }

    func clearRecent() {
        recentArchives = []
        UserDefaults.standard.removeObject(forKey: Self.recentKey)
    }

    // MARK: Progress helper

    nonisolated static func apply(_ update: ProgressUpdate, to state: JobState) {
        DispatchQueue.main.async {
            if let percent = update.percent {
                state.progress = Double(percent) / 100.0
            }
            if let item = update.item, !item.isEmpty {
                state.detail = item
            }
        }
    }
}
