import SwiftUI
import SevenZipCore
import AppKit

struct ArchiveInfoSheet: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let listing = model.listing {
                        summarySection(listing.info)
                        propertiesSection(listing.info)
                    } else {
                        Text("No archive open.")
                            .foregroundStyle(.secondary)
                    }
                    engineSection
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            HStack {
                Spacer()
                Button("Close") {
                    model.showInfoSheet = false
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .frame(width: 580, height: 560)
    }

    private var header: some View {
        HStack(spacing: 12) {
            if let url = model.archiveURL {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable()
                    .frame(width: 36, height: 36)
            } else {
                Image(systemName: "archivebox")
                    .font(.title2)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(model.archiveURL?.lastPathComponent ?? "Archive Info")
                    .font(.headline)
                if let url = model.archiveURL {
                    Text(url.path)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }
            }
            Spacer()
        }
        .padding(18)
    }

    private func summarySection(_ info: ArchiveInfo) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Overview")
                .font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 6) {
                infoRow("Type", info.displayType)
                if let size = info.physicalSize {
                    infoRow("Physical size", formattedBytes(size))
                }
                if let headers = info.headersSize {
                    infoRow("Headers size", formattedBytes(headers))
                }
                if let method = info.method {
                    infoRow("Method", method)
                }
                if let solid = info.solid {
                    infoRow("Solid", solid ? "Yes" : "No")
                }
                if let blocks = info.blocks {
                    infoRow("Blocks", "\(blocks)")
                }
                if let listing = model.listing {
                    infoRow("Entries", "\(listing.entries.count)")
                }
                if let tree = model.tree {
                    infoRow("Folders / Files", "\(tree.folderCount) / \(tree.fileCount)")
                    infoRow("Uncompressed size", formattedBytes(tree.totalSize))
                }
            }
        }
    }

    @ViewBuilder
    private func infoRow(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label)
                .foregroundStyle(.secondary)
                .gridColumnAlignment(.leading)
            Text(value)
                .textSelection(.enabled)
        }
    }

    private func propertiesSection(_ info: ArchiveInfo) -> some View {
        let keys = info.properties.keys
            .filter { $0 != "Path" }
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        return VStack(alignment: .leading, spacing: 8) {
            Text("Archive Properties")
                .font(.headline)
            if keys.isEmpty {
                Text("No properties reported.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(keys, id: \.self) { key in
                        HStack(alignment: .top, spacing: 12) {
                            Text(key)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(width: 130, alignment: .leading)
                            Text(info.properties[key] ?? "")
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(10)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    private var engineSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Engine")
                .font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 5) {
                infoRow("Version", model.engineStatusText)
                if let url = model.engineInfo?.executableURL {
                    infoRow("Path", url.path)
                }
            }
            .font(.caption)
        }
    }
}
