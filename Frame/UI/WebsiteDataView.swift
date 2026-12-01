import SwiftUI

/// The sites that keep data in normal windows, to be removed one by one.
struct WebsiteDataView: View {
    @Environment(\.dismiss) private var dismiss
    private let profile = BrowsingProfile.shared
    @State private var sites: [String]?
    @State private var selection: Set<String> = []
    @State private var search = ""

    private var shown: [String] {
        (sites ?? []).filter { search.isEmpty || $0.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        VStack(spacing: 12) {
            TextField("Search", text: $search)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
            List(shown, id: \.self, selection: $selection) { Text($0) }
                .overlay {
                    if sites == nil { ProgressView() } else if shown.isEmpty { Text("No website data").foregroundStyle(.secondary) }
                }
            HStack {
                Button("Remove") { remove(selection.intersection(shown)) }
                    .disabled(selection.isDisjoint(with: shown))
                Text("Removing a site’s data may sign you out of it.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding()
        .frame(width: 480, height: 400)
        .task { sites = await profile.sites() }
    }

    private func remove(_ chosen: Set<String>) {
        Task {
            await profile.clear(sites: chosen)
            selection = []
            sites = await profile.sites()
        }
    }
}
