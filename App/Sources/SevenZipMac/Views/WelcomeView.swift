import SwiftUI
import AppKit

struct WelcomeView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Spacer(minLength: 24)

                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 108, height: 108)

                VStack(spacing: 6) {
                    Text("SevenZip")
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                    Text("A native macOS GUI for the official 7-Zip engine")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 12) {
                    Button {
                        model.showOpenPanel()
                    } label: {
                        Label("Open Archive…", systemImage: "folder")
                            .frame(minWidth: 128)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)

                    Button {
                        model.chooseSourcesAndPresentNewArchive()
                    } label: {
                        Label("New Archive…", systemImage: "doc.badge.plus")
                            .frame(minWidth: 128)
                    }
                    .controlSize(.large)
                }

                dropZone

                if !model.recentArchives.isEmpty {
                    recentSection
                }

                engineFooter
                Spacer(minLength: 16)
            }
            .padding(.horizontal, 36)
            .padding(.vertical, 16)
            .frame(maxWidth: 680)
            .frame(maxWidth: .infinity)
        }
    }

    private var dropZone: some View {
        VStack(spacing: 8) {
            Image(systemName: "arrow.down.doc")
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(.secondary)
            Text("Drop archives here to open them")
                .font(.callout)
            Text("or drop files and folders to create a new archive")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [7, 5]))
                .foregroundStyle(Color.secondary.opacity(0.45))
        )
        .background(Color.primary.opacity(0.025), in: RoundedRectangle(cornerRadius: 14))
    }

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Recent Archives")
                    .font(.headline)
                Spacer()
                Button("Clear") {
                    model.clearRecent()
                }
                .buttonStyle(.link)
                .font(.caption)
            }

            VStack(spacing: 4) {
                ForEach(model.recentArchives, id: \.self) { url in
                    RecentRow(url: url) {
                        Task { await model.openArchive(url) }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var engineFooter: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(model.engineMissing ? Color.orange : Color.green)
                .frame(width: 7, height: 7)
            Text(model.engineStatusText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .help(model.engineInfo?.executableURL.path ?? "")
            if model.engineMissing {
                Button("Locate 7zz…") {
                    model.chooseEngineBinary()
                }
                .controlSize(.small)
            } else {
                Text("•")
                    .foregroundStyle(.tertiary)
                Text("Supports 7z, ZIP, RAR, TAR, GZIP, XZ and more")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.top, 4)
    }
}

private struct RecentRow: View {
    let url: URL
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable()
                    .frame(width: 22, height: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(url.lastPathComponent)
                        .font(.callout.weight(.medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(url.deletingLastPathComponent().path)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.head)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.primary.opacity(hovering ? 0.08 : 0.035))
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
