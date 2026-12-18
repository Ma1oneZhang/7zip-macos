import Foundation
import Darwin

// MARK: - Errors

public enum SevenZipFailure: Error, LocalizedError, Sendable {
    case engineNotFound
    case launchFailed(String)
    case commandFailed(
        command: String,
        exitCode: Int32,
        message: String,
        rawOutput: String,
        isPasswordProblem: Bool,
        isCancelled: Bool
    )

    public var message: String {
        switch self {
        case .engineNotFound:
            return "The 7-Zip engine (7zz) was not found. Install it with `brew install sevenzip` or pick a 7zz binary in Settings."
        case .launchFailed(let message):
            return "Could not launch the 7-Zip engine: \(message)"
        case .commandFailed(_, _, let message, _, _, _):
            return message
        }
    }

    public var errorDescription: String? { message }

    public var isPasswordProblem: Bool {
        if case .commandFailed(_, _, _, _, let flag, _) = self { return flag }
        return false
    }

    public var isCancelled: Bool {
        if case .commandFailed(_, _, _, _, _, let flag) = self { return flag }
        return false
    }
}

// MARK: - Engine info

public struct EngineInfo: Equatable, Sendable {
    public let executableURL: URL
    public let version: String?

    public init(executableURL: URL, version: String?) {
        self.executableURL = executableURL
        self.version = version
    }

    public var isBundled: Bool {
        executableURL.path.contains(".app/Contents/Resources/bin/")
    }

    public var displayName: String {
        if let version { return "7-Zip \(version)" }
        return "7-Zip"
    }

    public var sourceDescription: String {
        isBundled ? "bundled" : "external"
    }
}

// MARK: - Job (cancellation handle)

public final class SevenZipJob: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var cancelled = false

    public init() {}

    public var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func attach(_ process: Process) {
        lock.lock()
        self.process = process
        let shouldCancel = cancelled
        lock.unlock()
        if shouldCancel {
            process.terminate()
        }
    }

    public func cancel() {
        lock.lock()
        cancelled = true
        let running = process
        lock.unlock()
        guard let running, running.isRunning else { return }
        running.terminate()
        DispatchQueue.global().asyncAfter(deadline: .now() + 1.5) {
            if running.isRunning {
                kill(running.processIdentifier, SIGKILL)
            }
        }
    }
}

// MARK: - Low-level process runner

private final class OutputBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var out = Data()
    private var err = Data()

    func append(_ data: Data, isStdout: Bool) {
        lock.lock()
        if isStdout { out.append(data) } else { err.append(data) }
        lock.unlock()
    }

    var stdout: String {
        lock.lock()
        defer { lock.unlock() }
        return String(decoding: out, as: UTF8.self)
    }

    var stderr: String {
        lock.lock()
        defer { lock.unlock() }
        return String(decoding: err, as: UTF8.self)
    }
}

public enum SevenZipProcess {

    /// Runs `7zz` and returns its result. `stdin` is always `/dev/null` so 7zz can
    /// never block waiting for a password or confirmation prompt on a terminal.
    public static func run(
        executable: URL,
        arguments: [String],
        job: SevenZipJob? = nil,
        onStdout: (@Sendable (String) -> Void)? = nil
    ) async throws -> ProcessResult {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<ProcessResult, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = executable
                process.arguments = arguments
                let outPipe = Pipe()
                let errPipe = Pipe()
                process.standardOutput = outPipe
                process.standardError = errPipe
                process.standardInput = FileHandle.nullDevice

                do {
                    try process.run()
                } catch {
                    continuation.resume(throwing: SevenZipFailure.launchFailed(error.localizedDescription))
                    return
                }

                job?.attach(process)
                let buffer = OutputBuffer()
                let group = DispatchGroup()
                let readQueue = DispatchQueue(label: "sevenzip.pipe", attributes: .concurrent)

                group.enter()
                readQueue.async {
                    let handle = outPipe.fileHandleForReading
                    while true {
                        let data: Data?
                        do {
                            data = try handle.read(upToCount: 65536)
                        } catch {
                            break
                        }
                        guard let data, !data.isEmpty else { break }
                        buffer.append(data, isStdout: true)
                        onStdout?(String(decoding: data, as: UTF8.self))
                    }
                    group.leave()
                }

                group.enter()
                readQueue.async {
                    let handle = errPipe.fileHandleForReading
                    while true {
                        let data: Data?
                        do {
                            data = try handle.read(upToCount: 65536)
                        } catch {
                            break
                        }
                        guard let data, !data.isEmpty else { break }
                        buffer.append(data, isStdout: false)
                    }
                    group.leave()
                }

                process.waitUntilExit()
                group.wait()

                let result = ProcessResult(
                    exitCode: process.terminationStatus,
                    stdout: buffer.stdout,
                    stderr: buffer.stderr,
                    wasCancelled: job?.isCancelled ?? false
                )
                continuation.resume(returning: result)
            }
        }
    }
}

// MARK: - Engine

public struct SevenZipEngine: Sendable {
    public let executableURL: URL

    public init(executableURL: URL) {
        self.executableURL = executableURL
    }

    // MARK: Location

    public static func locate(customPath: String? = nil) -> URL? {
        var candidates: [URL] = []

        if let customPath, !customPath.isEmpty {
            let expanded = (customPath as NSString).expandingTildeInPath
            candidates.append(URL(fileURLWithPath: expanded))
        }

        // Bundled engine inside the .app.
        if let resources = Bundle.main.resourceURL {
            candidates.append(resources.appendingPathComponent("bin/7zz"))
        }
        // Development fallback when running `swift run` from the repo.
        let cwd = FileManager.default.currentDirectoryPath
        candidates.append(URL(fileURLWithPath: cwd).appendingPathComponent("Vendor/7zz"))
        if let executableDir = Bundle.main.executableURL?.deletingLastPathComponent() {
            let repoRoot = executableDir.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            candidates.append(repoRoot.appendingPathComponent("Vendor/7zz"))
        }

        candidates += [
            "/opt/homebrew/bin/7zz",
            "/usr/local/bin/7zz",
            "/opt/local/bin/7zz",
            "/usr/bin/7zz",
        ].map { URL(fileURLWithPath: $0) }

        for url in candidates where FileManager.default.isExecutableFile(atPath: url.path) {
            return url
        }

        if let path = ProcessInfo.processInfo.environment["PATH"] {
            for directory in path.split(separator: ":") {
                let candidate = URL(fileURLWithPath: String(directory)).appendingPathComponent("7zz")
                if FileManager.default.isExecutableFile(atPath: candidate.path) {
                    return candidate
                }
            }
        }
        return nil
    }

    public static func parseVersion(from text: String) -> String? {
        guard let lineRange = text.range(of: #"7-Zip[^\n]*?\s\d+\.\d+"#, options: .regularExpression) else {
            return nil
        }
        let line = String(text[lineRange])
        guard let numberRange = line.range(of: #"\d+\.\d+"#, options: .regularExpression) else {
            return nil
        }
        return String(line[numberRange])
    }

    public func fetchInfo() async -> EngineInfo {
        let version = await Self.version(executableURL: executableURL)
        return EngineInfo(executableURL: executableURL, version: version)
    }

    public static func version(executableURL: URL) async -> String? {
        guard let result = try? await SevenZipProcess.run(executable: executableURL, arguments: []) else {
            return nil
        }
        return parseVersion(from: result.combinedOutput)
    }

    // MARK: Error helpers

    static func looksLikePasswordProblem(_ text: String) -> Bool {
        let lowered = text.lowercased()
        let keywords = [
            "enter password",
            "wrong password",
            "cannot open encrypted archive",
            "can not open encrypted archive",
            "data error in encrypted file",
            "encrypted archive",
        ]
        return keywords.contains { lowered.contains($0) }
    }

    public static func cleanedMessage(stdout: String, stderr: String, exitCode: Int32) -> String {
        let err = normalizeWhitespace(stderr.trimmingCharacters(in: .whitespacesAndNewlines))
        if !err.isEmpty { return err }

        let lines = stdout
            .components(separatedBy: .newlines)
            .map { $0.replacingOccurrences(of: "\u{08}", with: "").trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let keywords = [
            "error", "can't", "cannot", "can not", "wrong", "unsupported",
            "no such", "not found", "is not", "fail", "break signaled",
            "enter password", "there are some data",
        ]
        let matched = lines.filter { line in
            let lowered = line.lowercased()
            return keywords.contains { lowered.contains($0) }
        }
        if !matched.isEmpty {
            return normalizeWhitespace(matched.suffix(4).joined(separator: "\n"))
        }
        if exitCode != 0 {
            return normalizeWhitespace(lines.suffix(3).joined(separator: "\n"))
        }
        return ""
    }

    private static func normalizeWhitespace(_ text: String) -> String {
        // Collapse 3+ blank lines into a single blank line.
        let lines = text.components(separatedBy: .newlines)
        var result: [String] = []
        var blankRun = 0
        for line in lines {
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                blankRun += 1
                if blankRun <= 1 { result.append("") }
            } else {
                blankRun = 0
                result.append(line)
            }
        }
        return result.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func makeFailure(command: String, result: ProcessResult) -> SevenZipFailure {
        let combined = result.stdout + "\n" + result.stderr
        let message = Self.cleanedMessage(stdout: result.stdout, stderr: result.stderr, exitCode: result.exitCode)
        return .commandFailed(
            command: command,
            exitCode: result.exitCode,
            message: message.isEmpty ? "7-Zip exited with code \(result.exitCode)." : message,
            rawOutput: combined,
            isPasswordProblem: Self.looksLikePasswordProblem(combined),
            isCancelled: result.wasCancelled
        )
    }

    private func makeCancelledFailure(command: String, result: ProcessResult) -> SevenZipFailure {
        .commandFailed(
            command: command,
            exitCode: result.exitCode,
            message: "Cancelled",
            rawOutput: result.combinedOutput,
            isPasswordProblem: false,
            isCancelled: true
        )
    }

    // MARK: Operations

    public func list(archive: URL, password: String? = nil, job: SevenZipJob? = nil) async throws -> ArchiveListing {
        let arguments = SevenZipCommands.listArguments(archive: archive, password: password)
        let result = try await SevenZipProcess.run(executable: executableURL, arguments: arguments, job: job)

        if result.wasCancelled {
            throw makeCancelledFailure(command: "List", result: result)
        }

        var listing = ArchiveListingParser.parse(result.stdout)
        let hasContent = !listing.info.type.isEmpty || !listing.entries.isEmpty

        if result.exitCode == 0 || (result.exitCode == 1 && hasContent) {
            if result.exitCode == 1 {
                listing.warnings = Self.cleanedMessage(stdout: result.stdout, stderr: result.stderr, exitCode: result.exitCode)
            }
            return listing
        }
        throw makeFailure(command: "List", result: result)
    }

    private func runOperation(
        command: String,
        arguments: [String],
        job: SevenZipJob?,
        onProgress: (@Sendable (ProgressUpdate) -> Void)?
    ) async throws -> ProcessResult {
        let feeder = ProgressFeeder(onProgress: onProgress)
        let result = try await SevenZipProcess.run(
            executable: executableURL,
            arguments: arguments,
            job: job,
            onStdout: { chunk in feeder.feed(chunk) }
        )
        if result.wasCancelled {
            throw makeCancelledFailure(command: command, result: result)
        }
        if result.exitCode == 0 || result.exitCode == 1 {
            return result
        }
        throw makeFailure(command: command, result: result)
    }

    public func extract(
        archive: URL,
        options: ExtractOptions,
        job: SevenZipJob? = nil,
        onProgress: (@Sendable (ProgressUpdate) -> Void)? = nil
    ) async throws -> ProcessResult {
        let arguments = SevenZipCommands.extractArguments(archive: archive, options: options)
        return try await runOperation(command: "Extract", arguments: arguments, job: job, onProgress: onProgress)
    }

    public func create(
        archive: URL,
        sources: [URL],
        options: CreateOptions,
        job: SevenZipJob? = nil,
        onProgress: (@Sendable (ProgressUpdate) -> Void)? = nil
    ) async throws -> ProcessResult {
        let arguments = SevenZipCommands.createArguments(archive: archive, sources: sources, options: options)
        return try await runOperation(command: "Create", arguments: arguments, job: job, onProgress: onProgress)
    }

    public func add(
        archive: URL,
        sources: [URL],
        password: String? = nil,
        job: SevenZipJob? = nil,
        onProgress: (@Sendable (ProgressUpdate) -> Void)? = nil
    ) async throws -> ProcessResult {
        let arguments = SevenZipCommands.addArguments(archive: archive, sources: sources, password: password)
        return try await runOperation(command: "Add", arguments: arguments, job: job, onProgress: onProgress)
    }

    public func test(
        archive: URL,
        password: String? = nil,
        job: SevenZipJob? = nil,
        onProgress: (@Sendable (ProgressUpdate) -> Void)? = nil
    ) async throws -> ProcessResult {
        let arguments = SevenZipCommands.testArguments(archive: archive, password: password)
        return try await runOperation(command: "Test", arguments: arguments, job: job, onProgress: onProgress)
    }

    public func delete(
        archive: URL,
        paths: [String],
        password: String? = nil,
        job: SevenZipJob? = nil,
        onProgress: (@Sendable (ProgressUpdate) -> Void)? = nil
    ) async throws -> ProcessResult {
        let arguments = SevenZipCommands.deleteArguments(archive: archive, paths: paths, password: password)
        return try await runOperation(command: "Delete", arguments: arguments, job: job, onProgress: onProgress)
    }
}
