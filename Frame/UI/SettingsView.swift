import SwiftUI

struct SettingsView: View {
    @AppStorage(SettingsKey.searchEngine) private var engine = SearchEngine.default
    @AppStorage(SettingsKey.customSearchTemplate) private var customTemplate = ""
    @AppStorage(SettingsKey.blockingLevel) private var blockingLevel = BlockingLevel.default
    private let blocker = ContentBlocker.shared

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
                Picker("Block ads and trackers", selection: $blockingLevel) {
                    ForEach(BlockingLevel.allCases) { Text($0.name).tag($0) }
                }
                .onChange(of: blockingLevel) { blocker.levelDidChange() }
                ForEach(blocker.allowedSites, id: \.self) { site in
                    LabeledContent("Not blocking on \(site)") {
                        Button("Block Again") { blocker.removeAllowed(site) }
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
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }
}
