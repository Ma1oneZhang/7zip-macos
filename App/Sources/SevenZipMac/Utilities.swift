import SwiftUI
import AppKit

private let sharedByteFormatter: ByteCountFormatter = {
    let formatter = ByteCountFormatter()
    formatter.countStyle = .file
    formatter.allowedUnits = [.useBytes, .useKB, .useMB, .useGB, .useTB]
    formatter.includesUnit = true
    formatter.isAdaptive = true
    return formatter
}()

private let sharedDateFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.locale = Locale.current
    formatter.dateFormat = "yyyy-MM-dd HH:mm"
    return formatter
}()

func formattedBytes(_ value: UInt64) -> String {
    sharedByteFormatter.string(fromByteCount: Int64(clamping: value))
}

func formattedDate(_ date: Date) -> String {
    sharedDateFormatter.string(from: date)
}

func isDirectoryURL(_ url: URL) -> Bool {
    var isDirectory: ObjCBool = false
    return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
}

private let archiveExtensions: Set<String> = [
    "7z", "zip", "zipx", "rar", "tar", "gz", "tgz", "bz2", "tbz", "tbz2",
    "xz", "txz", "lzma", "lz", "zst", "tzst", "z", "taz", "wim", "swm", "esd",
    "iso", "udf", "dmg", "img", "cab", "msi", "chm", "arj", "lzh", "lha",
    "cpio", "rpm", "deb", "jar", "war", "ear", "apk", "xpi", "xar", "001",
    "z01", "z02", "br", "lz4", "lz5", "lzip", "tz",
]

func isArchiveLikeURL(_ url: URL) -> Bool {
    if isDirectoryURL(url) { return false }
    return archiveExtensions.contains(url.pathExtension.lowercased())
}

/// Opens a folder in Finder, or selects a file in its parent folder.
func revealInFinder(_ url: URL) {
    if isDirectoryURL(url) {
        NSWorkspace.shared.open(url)
    } else {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}

func makeAlert(_ info: AlertInfo) -> Alert {
    if let url = info.showInFinderURL {
        return Alert(
            title: Text(info.title),
            message: Text(info.message),
            primaryButton: .default(Text("Show in Finder")) {
                revealInFinder(url)
            },
            secondaryButton: .cancel(Text("OK"))
        )
    }
    return Alert(
        title: Text(info.title),
        message: Text(info.message),
        dismissButton: .default(Text("OK"))
    )
}
