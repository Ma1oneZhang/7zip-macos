import Foundation

/// Parses the output of `7zz l -slt -sccUTF-8`.
public enum ArchiveListingParser {

    public static func parse(_ output: String) -> ArchiveListing {
        let text = output
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = text.components(separatedBy: "\n")

        // Locate the archive header block: between a line that is exactly "--"
        // and the next line made only of dashes ("----------").
        var headerStart: Int?
        var separatorIndex: Int?
        var index = 0
        while index < lines.count {
            let trimmed = lines[index].trimmingCharacters(in: .whitespaces)
            if headerStart == nil {
                if trimmed == "--" {
                    headerStart = index + 1
                }
            } else if isDashLine(trimmed) {
                separatorIndex = index
                break
            }
            index += 1
        }

        var info = ArchiveInfo()

        if let start = headerStart, let sep = separatorIndex, start <= sep {
            let headerProps = parseProperties(lines[start..<sep])
            info = makeInfo(from: headerProps)
        } else if headerStart == nil, let sep = separatorIndex {
            // Header marker missing (some unusual outputs): info stays empty.
            _ = sep
        }

        // Entries live after the separator, separated by blank lines.
        var entries: [ArchiveEntry] = []
        let entryStart = (separatorIndex ?? (headerStart ?? lines.count)) + 1
        if entryStart < lines.count {
            var block: [(String, String)] = []
            func flush() {
                guard !block.isEmpty else { return }
                if let entry = makeEntry(from: block) {
                    entries.append(entry)
                }
                block.removeAll(keepingCapacity: true)
            }
            for line in lines[entryStart...] {
                if line.trimmingCharacters(in: .whitespaces).isEmpty {
                    flush()
                    continue
                }
                if let pair = parsePropertyLine(line) {
                    block.append(pair)
                }
            }
            flush()
        }

        return ArchiveListing(info: info, entries: entries)
    }

    // MARK: - Property parsing

    private static func isDashLine(_ line: String) -> Bool {
        guard line.count >= 3 else { return false }
        return line.allSatisfy { $0 == "-" }
    }

    /// Splits `Key = Value` on the first " = " (or "=").
    private static func parsePropertyLine(_ rawLine: String) -> (String, String)? {
        let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return nil }
        if let range = line.range(of: " = ") {
            let key = String(line[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
            let value = String(line[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty else { return nil }
            return (key, value)
        }
        // Tolerate "Key=Value" without spaces for a few well-known keys.
        if let range = line.range(of: "=") {
            let key = String(line[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
            let value = String(line[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            if !key.isEmpty, !key.contains(" "), key.first?.isLetter == true {
                return (key, value)
            }
        }
        return nil
    }

    private static func parseProperties(_ lines: ArraySlice<String>) -> [String: String] {
        var props: [String: String] = [:]
        for line in lines {
            if let (key, value) = parsePropertyLine(line) {
                props[key] = value
            }
        }
        return props
    }

    private static func makeInfo(from props: [String: String]) -> ArchiveInfo {
        ArchiveInfo(
            path: props["Path"] ?? "",
            type: props["Type"] ?? "",
            physicalSize: parseUInt(props["Physical Size"]),
            headersSize: parseUInt(props["Headers Size"]),
            method: nonEmpty(props["Method"]),
            solid: props["Solid"].map { $0 == "+" },
            blocks: props["Blocks"].flatMap { Int($0.trimmingCharacters(in: .whitespaces)) },
            properties: props
        )
    }

    private static func makeEntry(from pairs: [(String, String)]) -> ArchiveEntry? {
        var props: [String: String] = [:]
        for (key, value) in pairs where props[key] == nil {
            props[key] = value
        }
        guard let rawPath = props["Path"] else { return nil }
        let trimmedPath = rawPath.trimmingCharacters(in: .whitespaces)
        guard !trimmedPath.isEmpty else { return nil }

        let normalizedPath = normalizePath(trimmedPath)
        guard !normalizedPath.isEmpty else { return nil }
        let name = normalizedPath.split(separator: "/").last.map(String.init) ?? normalizedPath

        let attributes = nonEmpty(props["Attributes"])
        let folderFlag = props["Folder"]?.trimmingCharacters(in: .whitespaces) == "+"
        let trailingSlash = trimmedPath.hasSuffix("/")
        let attributeIsDir = attributes?.hasPrefix("D") ?? false
        let isDirectory = folderFlag || trailingSlash || attributeIsDir

        let size = parseUInt(props["Size"])
        let packedSize = parseUInt(props["Packed Size"])
        let modified = parseDate(props["Modified"])
        let created = parseDate(props["Created"])
        let crc = nonEmpty(props["CRC"])?.uppercased()
        let method = isDirectory ? nil : nonEmpty(props["Method"])
        let encrypted = props["Encrypted"]?.trimmingCharacters(in: .whitespaces) == "+"

        return ArchiveEntry(
            path: normalizedPath,
            name: name,
            isDirectory: isDirectory,
            size: size,
            packedSize: packedSize,
            modified: modified,
            created: created,
            crc: crc,
            method: method,
            encrypted: encrypted,
            attributes: attributes
        )
    }

    // MARK: - Value helpers

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func parseUInt(_ value: String?) -> UInt64? {
        guard let value else { return nil }
        let cleaned = value.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: " ", with: "")
        guard !cleaned.isEmpty else { return nil }
        return UInt64(cleaned)
    }

    /// Parses timestamps such as "2026-12-18 14:01:55", "2026-12-18 14:01:55.5203281"
    /// or "2026-12-18". Returns dates in the current calendar/time zone.
    static func parseDate(_ value: String?) -> Date? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // Drop fractional seconds if present.
        let main = trimmed.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
            .first.map(String.init) ?? trimmed
        let dateAndTime = main.split(separator: " ", omittingEmptySubsequences: true)
        guard let datePart = dateAndTime.first else { return nil }

        let dateComps = datePart.split(separator: "-")
        guard dateComps.count == 3,
              let year = Int(dateComps[0]),
              let month = Int(dateComps[1]),
              let day = Int(dateComps[2]) else { return nil }

        var hour = 0, minute = 0, second = 0
        if dateAndTime.count >= 2 {
            let timeComps = dateAndTime[1].split(separator: ":")
            guard timeComps.count >= 2,
                  let h = Int(timeComps[0]),
                  let m = Int(timeComps[1]) else { return nil }
            hour = h
            minute = m
            if timeComps.count >= 3, let s = Int(timeComps[2]) { second = s }
            else { second = 0 }
        }

        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        components.second = second
        return Calendar.current.date(from: components)
    }

    /// Normalizes an archive path: `/` separators, no `.` components, no leading/trailing slashes.
    static func normalizePath(_ raw: String) -> String {
        let parts = raw.split(separator: "/", omittingEmptySubsequences: true)
            .map(String.init)
            .filter { $0 != "." }
        return parts.joined(separator: "/")
    }
}
