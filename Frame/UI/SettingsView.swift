import SwiftUI

struct SettingsView: View {
    @AppStorage(SettingsKey.searchEngine) private var engine = SearchEngine.default
    @AppStorage(SettingsKey.customSearchTemplate) private var customTemplate = ""
    @AppStorage(SettingsKey.blockingLevel) private var blockingLevel = BlockingLevel.default
    @AppStorage(SettingsKey.restoresTabs) private var restoresTabs = true
    private let blocker = ContentBlocker.shared
    private let profile = BrowsingProfile.shared
    @State private var range = BrowsingProfile.Range.hour
    @State private var isConfirming = false
    @State private var isManagingSites = false

    var body: some View {
        Form {
            Picker("Search engine", selection: $engine) {
                ForEach(SearchEngine.allCases) { Text($0.name).tag($0) }
            }
            if engine == .custom {
                TextField("Search URL", text: $customTemplate, prompt: Text(verbatim: "https://example.com/search?q=%s"))
                    .autocorrectionDisabled()
                if SearchProvider.isValid(template: customTemplate) {
                    Text("%s is replaced by what you type.").foregroundStyle(.secondary)
                } else {
                    Text("Enter an https:// address containing %s. Until then, Frame uses \(SearchEngine.default.name).")
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Toggle("Reopen tabs from last time", isOn: $restoresTabs)
                    .onChange(of: restoresTabs) { SessionStore.shared.settingDidChange() }
            } footer: {
                Text("When Frame opens, its windows come back with the tabs they had. Pages load when you go to them. Private windows are never kept.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Section {
                Picker("Block ads and trackers", selection: $blockingLevel) {
                    ForEach(BlockingLevel.allCases) { Text($0.name).tag($0) }
                }
                .onChange(of: blockingLevel) { blocker.levelDidChange() }
                ForEach(profile.context.exceptions.sites, id: \.self) { site in
                    LabeledContent("Not blocking on \(site)") {
                        Button("Block Again") { profile.context.exceptions.remove(site) }
                    }
                }
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Strict also removes cookie banners, social widgets and newsletter pop-ups. Reload open pages to apply a change.")
                    Text("Uses [EasyList, EasyPrivacy and Fanboy’s Annoyances](https://easylist.to), by their authors. [Licence](https://easylist.to/pages/licence.html)")
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Section {
                LabeledContent("Clear browsing data") {
                    HStack {
                        Picker("Time range", selection: $range) {
                            ForEach(BrowsingProfile.Range.allCases) { Text($0.name).tag($0) }
                        }
                        .labelsHidden()
                        .fixedSize()
                        if profile.isClearing {
                            ProgressView().controlSize(.small)
                        } else {
                            Button("Clear…") { isConfirming = true }
                        }
                    }
                }
                LabeledContent("Website data") {
                    Button("Manage…") { isManagingSites = true }
                }
            } footer: {
                Text("Private windows (⇧⌘N) keep nothing once they close.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .confirmationDialog("Clear browsing data: \(range.name.lowercased())?", isPresented: $isConfirming) {
            Button("Clear", role: .destructive) { Task { await profile.clear(range) } }
        } message: {
            Text(range == .everything
                ? "This removes your history, all cookies, caches and other website data, signs you out of sites, turns blocking back on everywhere and closes all tabs in normal windows. Saved tabs stay."
                : "This removes history, cookies, caches and other website data from that time, and may sign you out of sites. Open pages can save data again.")
        }
        .sheet(isPresented: $isManagingSites) { WebsiteDataView() }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }
}
