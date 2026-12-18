import Foundation

/// A row in the archive browser: either an explicit entry or an implicit folder
/// synthesized from nested paths (zip files sometimes omit directory entries).
public struct ArchiveNode: Identifiable, Hashable, Sendable {
    public let path: String
    public let name: String
    public let isDirectory: Bool
    public let entry: ArchiveEntry?
    public let size: UInt64?
    public let packedSize: UInt64?
    public let modified: Date?
    public let crc: String?
    public let method: String?
    public let encrypted: Bool
    public let childrenCount: Int

    public var id: String { path }

    // Comparable helpers used as Table column sort keys.
    public var nameSort: String { name.localizedLowercase }
    public var sizeSort: UInt64 { size ?? 0 }
    public var packedSort: UInt64 { packedSize ?? 0 }
    public var modifiedSort: Date { modified ?? Date.distantPast }
    public var methodSort: String { method ?? "" }
    public var crcSort: String { crc ?? "" }
    public var encryptedSort: Int { encrypted ? 1 : 0 }

    public init(
        path: String,
        name: String,
        isDirectory: Bool,
        entry: ArchiveEntry?,
        size: UInt64?,
        packedSize: UInt64?,
        modified: Date?,
        crc: String?,
        method: String?,
        encrypted: Bool,
        childrenCount: Int
    ) {
        self.path = path
        self.name = name
        self.isDirectory = isDirectory
        self.entry = entry
        self.size = size
        self.packedSize = packedSize
        self.modified = modified
        self.crc = crc
        self.method = method
        self.encrypted = encrypted
        self.childrenCount = childrenCount
    }
}

/// Directory tree built from a flat list of archive entries.
public struct ArchiveTree: Sendable {
    public let topLevel: [ArchiveNode]
    private let childMap: [String: [ArchiveNode]]
    public let totalSize: UInt64
    public let fileCount: Int
    public let folderCount: Int
    public let explicitEntryCount: Int

    private final class Builder {
        var entry: ArchiveEntry?
        var isDirectory = false
        var children: [String: Builder] = [:]
    }

    public init(entries: [ArchiveEntry]) {
        let root = Builder()
        root.isDirectory = true
        var explicitCount = 0

        for entry in entries {
            let components = entry.path.split(separator: "/").map(String.init)
            guard !components.isEmpty else { continue }
            var current = root
            for (index, component) in components.enumerated() {
                let isLast = index == components.count - 1
                let child: Builder
                if let existing = current.children[component] {
                    child = existing
                } else {
                    child = Builder()
                    current.children[component] = child
                }
                if isLast {
                    explicitCount += 1
                    if entry.isDirectory {
                        child.isDirectory = true
                        if child.entry == nil { child.entry = entry }
                    } else if !child.isDirectory {
                        child.entry = entry
                    }
                } else {
                    child.isDirectory = true
                }
                current = child
            }
        }

        var childMap: [String: [ArchiveNode]] = [:]
        var fileCount = 0
        var folderCount = 0

        func build(path: String, builder: Builder) -> ArchiveNode {
            let name = path.split(separator: "/").last.map(String.init) ?? path
            let sortedKeys = builder.children.keys.sorted { lhs, rhs in
                let left = builder.children[lhs]!
                let right = builder.children[rhs]!
                if left.isDirectory != right.isDirectory { return left.isDirectory }
                return lhs.localizedStandardCompare(rhs) == .orderedAscending
            }

            var childNodes: [ArchiveNode] = []
            childNodes.reserveCapacity(sortedKeys.count)
            var directorySize: UInt64 = 0
            var hasCompletePackedSizes = true
            var packedSum: UInt64 = 0
            var latestModified: Date?
            var anyEncrypted = builder.entry?.encrypted ?? false

            for key in sortedKeys {
                let childBuilder = builder.children[key]!
                let childPath = path.isEmpty ? key : path + "/" + key
                let node = build(path: childPath, builder: childBuilder)
                childNodes.append(node)
                directorySize += node.size ?? 0
                if let packed = node.packedSize {
                    packedSum += packed
                } else {
                    hasCompletePackedSizes = false
                }
                if let modified = node.modified {
                    if let existing = latestModified {
                        if modified > existing { latestModified = modified }
                    } else {
                        latestModified = modified
                    }
                }
                if node.encrypted { anyEncrypted = true }
            }

            if builder.isDirectory {
                if !path.isEmpty {
                    folderCount += 1
                    childMap[path] = childNodes
                }
                return ArchiveNode(
                    path: path,
                    name: name,
                    isDirectory: true,
                    entry: builder.entry,
                    size: directorySize,
                    packedSize: hasCompletePackedSizes ? packedSum : nil,
                    modified: builder.entry?.modified ?? latestModified,
                    crc: nil,
                    method: nil,
                    encrypted: anyEncrypted,
                    childrenCount: childNodes.count
                )
            } else {
                fileCount += 1
                return ArchiveNode(
                    path: path,
                    name: name,
                    isDirectory: false,
                    entry: builder.entry,
                    size: builder.entry?.size,
                    packedSize: builder.entry?.packedSize,
                    modified: builder.entry?.modified,
                    crc: builder.entry?.crc,
                    method: builder.entry?.method,
                    encrypted: builder.entry?.encrypted ?? false,
                    childrenCount: 0
                )
            }
        }

        let sortedRootKeys = root.children.keys.sorted { lhs, rhs in
            let left = root.children[lhs]!
            let right = root.children[rhs]!
            if left.isDirectory != right.isDirectory { return left.isDirectory }
            return lhs.localizedStandardCompare(rhs) == .orderedAscending
        }
        var topLevel: [ArchiveNode] = []
        topLevel.reserveCapacity(sortedRootKeys.count)
        var sizeSum: UInt64 = 0
        for key in sortedRootKeys {
            let node = build(path: key, builder: root.children[key]!)
            topLevel.append(node)
            sizeSum += node.size ?? 0
        }
        childMap[""] = topLevel

        self.topLevel = topLevel
        self.childMap = childMap
        self.totalSize = sizeSum
        self.fileCount = fileCount
        self.folderCount = folderCount
        self.explicitEntryCount = explicitCount
    }

    public func children(of path: String) -> [ArchiveNode] {
        childMap[path] ?? []
    }

    public func node(at path: String) -> ArchiveNode? {
        guard !path.isEmpty else { return nil }
        let parent: String
        if let slash = path.lastIndex(of: "/") {
            parent = String(path[..<slash])
        } else {
            parent = ""
        }
        return childMap[parent]?.first { $0.path == path }
    }
}
