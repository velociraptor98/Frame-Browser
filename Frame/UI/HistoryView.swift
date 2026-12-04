import AppKit
import SwiftUI

/// The pages visited in normal windows, newest first, by day.
struct HistoryView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(BrowserModel.self) private var browser
    private let history = BrowsingProfile.shared.history
    @State private var entries: [HistoryEntry]?
    @State private var selection: Set<HistoryEntry.ID> = []
    @State private var search = ""

    /// Entries by day, in order.
    private var days: [(day: Date, entries: [HistoryEntry])] {
        let calendar = Calendar.current
        var days: [(day: Date, entries: [HistoryEntry])] = []
        for entry in entries ?? [] {
            let day = calendar.startOfDay(for: entry.date)
            if days.last?.day == day { days[days.count - 1].entries.append(entry) } else { days.append((day, [entry])) }
        }
        return days
    }

    var body: some View {
        VStack(spacing: 12) {
            TextField("Search History", text: $search)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
            List(selection: $selection) {
                ForEach(days, id: \.day) { day in
                    Section(Self.name(of: day.day)) {
                        ForEach(day.entries) { HistoryRow(entry: $0) }
                    }
                }
            }
            .contextMenu(forSelectionType: HistoryEntry.ID.self) { ids in
                if !ids.isEmpty {
                    Button("Open") { open(ids) }
                    if ids.count == 1, let entry = entry(ids.first) {
                        Button("Copy Link") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(entry.url.absoluteString, forType: .string)
                        }
                    }
                    Divider()
                    Button("Remove from History") { remove(ids) }
                }
            } primaryAction: { open($0) }
            .onDeleteCommand { remove(selection) }
            .overlay {
                if entries == nil {
                    ProgressView()
                } else if entries?.isEmpty == true {
                    Text(search.isEmpty ? "No history" : "No pages match").foregroundStyle(.secondary)
                }
            }
            HStack {
                Button("Remove") { remove(selection) }
                    .disabled(selection.isEmpty)
                Text("Private windows aren’t kept. Pages go after a year.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding()
        .frame(width: 560, height: 480)
        .task(id: search) {
            if !search.isEmpty { try? await Task.sleep(for: .milliseconds(150)) } // while typing
            guard !Task.isCancelled else { return }
            await reload()
        }
    }

    private func entry(_ id: HistoryEntry.ID?) -> HistoryEntry? { entries?.first { $0.id == id } }

    /// In the window's tabs, the first in place of a start page on display.
    private func open(_ ids: Set<HistoryEntry.ID>) {
        let chosen = (entries ?? []).filter { ids.contains($0.id) }
        guard !chosen.isEmpty else { return }
        dismiss()
        for entry in chosen.reversed() { browser.visit(entry.url) } // oldest first, so the newest ends up selected
    }

    /// Every visit to those pages, on any day.
    private func remove(_ ids: Set<HistoryEntry.ID>) {
        let urls = Set((entries ?? []).filter { ids.contains($0.id) }.map(\.url))
        guard !urls.isEmpty else { return }
        Task {
            for url in urls { await history.remove(url) }
            selection = []
            await reload()
        }
    }

    private func reload() async { entries = await history.entries(matching: search) }

    private static func name(of day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return String(localized: "Today") }
        if calendar.isDateInYesterday(day) { return String(localized: "Yesterday") }
        let isThisYear = calendar.isDate(day, equalTo: .now, toGranularity: .year)
        return isThisYear
            ? day.formatted(.dateTime.weekday(.wide).day().month(.wide))
            : day.formatted(.dateTime.weekday(.wide).day().month(.wide).year())
    }
}

private struct HistoryRow: View {
    let entry: HistoryEntry

    var body: some View {
        let host = entry.url.displayHost ?? entry.url.absoluteString
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title.isEmpty ? host : entry.title).lineLimit(1)
                Text(host)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.head) // the end of a host is the part that identifies the site
            }
            Spacer(minLength: 8)
            Text(entry.date, format: .dateTime.hour().minute())
                .font(.callout)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(.vertical, 2)
        .help(entry.url.absoluteString)
    }
}
