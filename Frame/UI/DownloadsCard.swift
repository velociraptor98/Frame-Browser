import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// At the foot of the rail, once something has been downloaded: a ring shows how far along what is
/// downloading is. Hovering opens the list, as a tab's preview opens; a click opens it at once.
struct DownloadsButton: View {
    @Environment(BrowserModel.self) private var browser
    let hover: TabHover
    @State private var isHovered = false

    var body: some View {
        let downloads = browser.downloads
        let isActive = !downloads.active.isEmpty
        let shape = RoundedRectangle(cornerRadius: 10, style: .circular)
        Button { hover.toggle(.downloads) } label: {
            ZStack {
                Image(systemName: isActive ? "arrow.down" : "arrow.down.circle")
                    .font(.system(size: isActive ? 12 : 15, weight: .medium))
                if isActive {
                    Circle().stroke(Color.overlay(0.16, light: 0.12), lineWidth: 2).frame(width: 22, height: 22)
                    Circle()
                        .trim(from: 0, to: downloads.fractionCompleted ?? 0.25)
                        .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: 22, height: 22)
                        .animation(Motion.ease(0.3), value: downloads.fractionCompleted)
                }
            }
            .foregroundStyle(Color.frameControl)
            .frame(width: TabRow.side, height: TabRow.side)
            .background(Color.overlay(isHovered || hover.shown == .downloads ? 0.08 : 0), in: shape)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { inside in
            isHovered = inside
            if inside { hover.enteredRow(.downloads) } else { hover.leftRow(.downloads) }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { hover.frames[.downloads] = $0 }
        .accessibilityLabel(isActive ? "Downloads, \(downloads.active.count) in progress" : "Downloads")
    }
}

/// What has been downloaded, newest first, in the card beside the rail's button.
struct DownloadsCard: View {
    @Environment(BrowserModel.self) private var browser
    let hover: TabHover
    let arrowY: CGFloat
    /// How tall the card may get.
    let available: CGFloat

    private static let header: CGFloat = 46
    private static let rowHeight: CGFloat = 52
    private static let listPadding: CGFloat = 6

    var body: some View {
        let downloads = browser.downloads
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("Downloads").font(.system(size: 13, weight: .semibold)).frame(maxWidth: .infinity, alignment: .leading)
                if downloads.items.contains(where: { $0.state != .downloading }) {
                    Button("Clear") { downloads.clear() }
                        .buttonStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.frameSecondary)
                        .help("Take finished downloads off the list. Their files stay.")
                }
            }
            .padding(EdgeInsets(top: 13, leading: 13, bottom: 10, trailing: 13))
            Rectangle().fill(Color.overlay(0.12, light: 0.1)).frame(height: 1).padding(.horizontal, 11)
            list(downloads)
        }
        .frame(width: 320)
        .popoverCard(arrowY: arrowY)
        .onChange(of: downloads.items.isEmpty) { _, isEmpty in if isEmpty { hover.dismiss() } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Downloads")
    }

    private func list(_ downloads: DownloadList) -> some View {
        let height = CGFloat(downloads.items.count) * Self.rowHeight + 2 * Self.listPadding
        return ScrollView(.vertical) {
            VStack(spacing: 0) {
                ForEach(downloads.items) { item in
                    DownloadRow(item: item) { downloads.remove(item) }
                        .frame(height: Self.rowHeight)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, Self.listPadding)
        }
        .scrollIndicators(.never)
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: max(Self.rowHeight, min(height, available - Self.header)))
        .clipped()
    }
}

private struct DownloadRow: View {
    let item: Download
    let remove: () -> Void
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 10) {
            FileIcon(item: item).frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.name)
                    .font(.system(size: 13))
                    .lineLimit(1)
                    .truncationMode(.middle) // the end is the extension, which says what it is
                if item.state == .downloading {
                    ProgressBar(fraction: item.fractionCompleted)
                }
                Text(status)
                    .font(.system(size: 11))
                    .foregroundStyle(isProblem ? Color.red.opacity(0.85) : Color.frameSecondary)
                    .lineLimit(1)
                    .monospacedDigit()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            action
        }
        .padding(.horizontal, 7)
        .frame(maxHeight: .infinity)
        .background(Color.overlay(isHovered ? 0.07 : 0, light: 0.05), in: .rect(cornerRadius: 9, style: .circular))
        .contentShape(.rect)
        .onHover { isHovered = $0 }
        .onTapGesture(count: 2) { if item.state == .finished { item.open() } }
        .contextMenu { menu }
        .help(item.state == .finished ? "Double-click to open" : "")
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Open") { item.open() }
    }

    @ViewBuilder
    private var action: some View {
        switch item.state {
        case .downloading:
            ToolButton("Stop", "xmark", width: 26, height: 26, radius: 13, action: item.stop)
        case .finished:
            ToolButton("Show in Finder", "magnifyingglass", enabled: item.fileExists, width: 26, height: 26, radius: 13, action: item.showInFinder)
        case .failed, .stopped:
            if item.canRetry { ToolButton("Try Again", "arrow.clockwise", width: 26, height: 26, radius: 13, action: item.retry) }
        }
    }

    @ViewBuilder
    private var menu: some View {
        if item.state == .finished {
            Button("Open") { item.open() }.disabled(!item.fileExists)
            Button("Show in Finder") { item.showInFinder() }.disabled(!item.fileExists)
            Divider()
        }
        if let source = item.source, ["http", "https"].contains(source.scheme?.lowercased()) {
            Button("Copy Address") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(source.absoluteString, forType: .string)
            }
        }
        Button(item.state == .downloading ? "Stop and Remove" : "Remove from List", action: remove)
    }

    private var isProblem: Bool {
        if case .failed = item.state { true } else { item.state == .finished && !item.fileExists }
    }

    private var status: String {
        let size = { (bytes: Int64) in ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
        switch item.state {
        case .downloading:
            guard item.receivedBytes > 0 else { return "Starting…" }
            if let expected = item.expectedBytes { return "\(size(item.receivedBytes)) of \(size(expected))" }
            return size(item.receivedBytes)
        case .finished:
            guard item.fileExists else { return "Moved or deleted" }
            let site = (item.page ?? item.source)?.displayHost
            return [item.receivedBytes > 0 ? size(item.receivedBytes) : nil, site].compactMap { $0 }.joined(separator: " — ")
        case .failed(let reason):
            return reason
        case .stopped:
            return "Stopped"
        }
    }
}

/// The file's own icon once it is there; until then, the one for its kind.
private struct FileIcon: View {
    let item: Download

    var body: some View {
        Image(nsImage: icon).resizable().interpolation(.high).opacity(item.state == .finished ? 1 : 0.6)
    }

    private var icon: NSImage {
        if let file = item.file, item.fileExists { return NSWorkspace.shared.icon(forFile: file.path) }
        let type = UTType(filenameExtension: (item.name as NSString).pathExtension) ?? .data
        return NSWorkspace.shared.icon(for: type)
    }
}

/// A thin bar; one that slides when the size isn't known.
private struct ProgressBar: View {
    let fraction: Double?

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.overlay(0.12, light: 0.1))
                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: geometry.size.width * (fraction ?? 0.3))
                    .animation(Motion.ease(0.3), value: fraction)
            }
        }
        .frame(height: 3)
    }
}
