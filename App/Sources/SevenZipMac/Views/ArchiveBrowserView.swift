import SwiftUI
import SevenZipCore
import AppKit

struct ArchiveBrowserView: View {
    @EnvironmentObject var model: AppModel
    @State private var filterText = ""

    private var baseNodes: [ArchiveNode] {
        model.tree?.children(of: model.currentPath) ?? []
    }

    private var visibleNodes: [ArchiveNode] {
        let query = filterText.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return baseNodes }
        return baseNodes.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        VStack(spacing: 0) {
            breadcrumbBar
            Divider()
            content
            Divider()
            statusBar
        }
        .onChange(of: model.currentPath) { _, _ in
            filterText = ""
        }
    }

    // MARK: Breadcrumb bar

    private var breadcrumbBar: some View {
        HStack(spacing: 6) {
            HStack(spacing: 2) {
                Button {
                    model.goBack()
                } label: {
                    Image(systemName: "chevron.left")
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.borderless)
                .disabled(!model.canGoBack)
                .help("Back (⌘[)")

                Button {
                    model.goForward()
                } label: {
                    Image(systemName: "chevron.right")
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.borderless)
                .disabled(!model.canGoForward)
                .help("Forward (⌘])")

                Button {
                    model.goUp()
                } label: {
                    Image(systemName: "arrow.up")
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.borderless)
                .disabled(!model.canGoUp)
                .help("Enclosing Folder (⌘↑)")
            }

            Divider().frame(height: 16)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(Array(model.breadcrumbs.enumerated()), id: \.offset) { index, crumb in
                        if index > 0 {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.tertiary)
                        }
                        let isLast = index == model.breadcrumbs.count - 1
                        Button {
                            model.navigate(to: crumb.path)
                        } label: {
                            HStack(spacing: 4) {
                                if index == 0 {
                                    Image(systemName: "archivebox")
                                        .font(.caption)
                                }
                                Text(crumb.name)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            .font(isLast ? .callout.weight(.semibold) : .callout)
                            .foregroundStyle(isLast ? Color.primary : Color.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(
                                RoundedRectangle(cornerRadius: 5)
                                    .fill(isLast ? Color.primary.opacity(0.08) : Color.clear)
                            )
                        }
                        .buttonStyle(.plain)
                        .help(crumb.path.isEmpty ? (model.archiveURL?.path ?? "") : crumb.path)
                    }
                }
            }

            Spacer(minLength: 8)

            HStack(spacing: 4) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("Filter", text: $filterText)
                    .textFieldStyle(.plain)
                    .font(.callout)
                    .frame(width: 140)
                if !filterText.isEmpty {
                    Button {
                        filterText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    // MARK: Archive table

    private var content: some View {
        ZStack {
            table
            if visibleNodes.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: baseNodes.isEmpty ? "folder" : "magnifyingglass")
                        .font(.system(size: 30))
                        .foregroundStyle(.tertiary)
                    Text(emptyMessage)
                        .foregroundStyle(.secondary)
                }
                .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyMessage: String {
        if !filterText.trimmingCharacters(in: .whitespaces).isEmpty {
            return "No items match “\(filterText)”"
        }
        if model.currentPath.isEmpty { return "This archive is empty" }
        return "This folder is empty"
    }

    private var table: some View {
        Table(visibleNodes, selection: $model.selection, sortOrder: $model.sortOrder) {
            TableColumn("Name", value: \.nameSort) { node in
                HStack(spacing: 6) {
                    Image(systemName: node.isDirectory ? "folder.fill" : fileSymbol(for: node))
                        .foregroundStyle(node.isDirectory ? Color.orange : Color.secondary)
                        .frame(width: 16)
                    Text(node.name)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if node.isDirectory {
                        Text("\(node.childrenCount)")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.primary.opacity(0.07), in: Capsule())
                    }
                    if node.encrypted {
                        Image(systemName: "lock.fill")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                            .help("Encrypted")
                    }
                }
            }
            .width(min: 180, ideal: 300, max: nil)

            TableColumn("Size", value: \.sizeSort) { node in
                Text(node.size.map { formattedBytes($0) } ?? "—")
                    .monospacedDigit()
                    .foregroundStyle(node.isDirectory ? Color.secondary : Color.primary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 70, ideal: 88, max: 120)

            TableColumn("Packed", value: \.packedSort) { node in
                Text(node.packedSize.map { formattedBytes($0) } ?? "—")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 70, ideal: 88, max: 120)

            TableColumn("Modified", value: \.modifiedSort) { node in
                Text(node.modified.map { formattedDate($0) } ?? "—")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .width(min: 115, ideal: 135, max: 170)

            TableColumn("Method", value: \.methodSort) { node in
                Text(node.method ?? "")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .width(min: 60, ideal: 95, max: 150)

            TableColumn("CRC", value: \.crcSort) { node in
                Text(node.crc ?? "")
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .width(min: 70, ideal: 84, max: 100)
        }
        .contextMenu(forSelectionType: String.self) { ids in
            contextMenu(ids: ids)
        } primaryAction: { ids in
            model.openNodes(ids)
        }
    }

    private func fileSymbol(for node: ArchiveNode) -> String {
        let ext = (node.name as NSString).pathExtension.lowercased()
        switch ext {
        case "7z", "zip", "rar", "gz", "tgz", "bz2", "xz", "zst", "tar":
            return "doc.zipper"
        case "txt", "md", "rtf", "pdf", "json", "xml", "csv":
            return "doc.text"
        case "png", "jpg", "jpeg", "gif", "heic", "webp", "tiff", "bmp":
            return "photo"
        default:
            return "doc.fill"
        }
    }

    @ViewBuilder
    private func contextMenu(ids: Set<String>) -> some View {
        let nodes = ids.compactMap { model.node(for: $0) }

        if let node = nodes.first, nodes.count == 1 {
            Button(node.isDirectory ? "Open Folder" : "Open") {
                model.openNodes(ids)
            }
        }

        Button("Extract Selected…") {
            model.presentExtractSheet(selectedPaths: nodes.map(\.path))
        }
        .disabled(nodes.isEmpty)

        if !nodes.isEmpty {
            Button(nodes.count == 1 ? "Copy Path" : "Copy Paths") {
                let text = nodes.map(\.path).joined(separator: "\n")
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }
        }

        Divider()

        Button("Test Archive") {
            model.testArchive()
        }

        Button("Archive Info") {
            model.showInfoSheet = true
        }

        Divider()

        Button("Delete from Archive…", role: .destructive) {
            model.confirmDelete(paths: nodes.map(\.path))
        }
        .disabled(nodes.isEmpty)
    }

    // MARK: Status bar

    private var statusBar: some View {
        HStack(spacing: 10) {
            if let tree = model.tree {
                Text("\(tree.folderCount) \(tree.folderCount == 1 ? "folder" : "folders"), \(tree.fileCount) \(tree.fileCount == 1 ? "file" : "files")")
                    .foregroundStyle(.secondary)
                Text("•").foregroundStyle(.tertiary)
                Text("Total \(formattedBytes(tree.totalSize))")
                    .foregroundStyle(.secondary)
            }

            if let password = model.archivePassword, !password.isEmpty {
                Label("Password stored", systemImage: "lock.fill")
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if let listing = model.listing {
                if let warnings = listing.warnings, !warnings.isEmpty {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .help(warnings)
                }
                Text(listing.info.displayType)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 4))
                    .foregroundStyle(Color.accentColor)
                if let size = listing.info.physicalSize {
                    Text(formattedBytes(size))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .font(.caption)
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(.bar)
    }
}
