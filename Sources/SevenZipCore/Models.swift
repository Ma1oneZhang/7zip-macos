import Foundation

/// One item inside an archive, as reported by `7zz l -slt`.
public struct ArchiveEntry: Identifiable, Hashable, Sendable {
    /// Normalized path inside the archive, using `/` separators, no leading or trailing slash.
    public let path: String
    public let name: String
    public let isDirectory: Bool
    public let size: UInt64?
    public let packedSize: UInt64?
    public let modified: Date?
    public let created: Date?
    public let crc: String?
    public let method: String?
    public let encrypted: Bool
    public let attributes: String?

    public var id: String { path }

    public init(
        path: String,
        name: String,
        isDirectory: Bool,
        size: UInt64? = nil,
        packedSize: UInt64? = nil,
        modified: Date? = nil,
        created: Date? = nil,
        crc: String? = nil,
        method: String? = nil,
        encrypted: Bool = false,
        attributes: String? = nil
    ) {
        self.path = path
        self.name = name
        self.isDirectory = isDirectory
        self.size = size
        self.packedSize = packedSize
        self.modified = modified
        self.created = created
        self.crc = crc
        self.method = method
        self.encrypted = encrypted
        self.attributes = attributes
    }
}

/// Properties describing the archive itself (the header block of `7zz l -slt`).
public struct ArchiveInfo: Equatable, Sendable {
    public var path: String
    public var type: String
    public var physicalSize: UInt64?
    public var headersSize: UInt64?
    public var method: String?
    public var solid: Bool?
    public var blocks: Int?
    public var properties: [String: String]

    public init(
        path: String = "",
        type: String = "",
        physicalSize: UInt64? = nil,
        headersSize: UInt64? = nil,
        method: String? = nil,
        solid: Bool? = nil,
        blocks: Int? = nil,
        properties: [String: String] = [:]
    ) {
        self.path = path
        self.type = type
        self.physicalSize = physicalSize
        self.headersSize = headersSize
        self.method = method
        self.solid = solid
        self.blocks = blocks
        self.properties = properties
    }

    public var displayType: String {
        type.isEmpty ? "ARCHIVE" : type.uppercased()
    }
}

public struct ArchiveListing: Equatable, Sendable {
    public var info: ArchiveInfo
    public var entries: [ArchiveEntry]
    public var warnings: String?

    public init(info: ArchiveInfo = ArchiveInfo(), entries: [ArchiveEntry] = [], warnings: String? = nil) {
        self.info = info
        self.entries = entries
        self.warnings = warnings
    }

    public var hasEncryptedContent: Bool {
        entries.contains { $0.encrypted }
    }
}

public struct ProgressUpdate: Equatable, Sendable {
    public var percent: Int?
    public var item: String?

    public init(percent: Int?, item: String?) {
        self.percent = percent
        self.item = item
    }
}

public struct ProcessResult: Sendable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String
    public let wasCancelled: Bool

    public init(exitCode: Int32, stdout: String, stderr: String, wasCancelled: Bool = false) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
        self.wasCancelled = wasCancelled
    }

    public var combinedOutput: String {
        if stderr.isEmpty { return stdout }
        if stdout.isEmpty { return stderr }
        return stdout + "\n" + stderr
    }
}
