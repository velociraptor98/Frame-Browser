import Foundation
import WebKit

/// The class names and IDs that are hidden on every page.
///
/// As WebKit rules they would cost each page some 40 ms and each frame 20, to match tens of thousands
/// of selectors against a few names. So a script looks up the names a page has instead. It knows
/// them by a Bloom filter, which hides at once but may be wrong about one name in 50,000; those are
/// checked here and shown again.
nonisolated struct GenericHiding: Codable, Equatable, Sendable {
    /// Selectors: `.name` or `#name`, in ASCII.
    var names: Set<String> = []
    /// Pages that the lists leave alone, as domains (with their subdomains) and address patterns.
    var sparedDomains: Set<String> = []
    var sparedPages: [String] = []

    /// Whether a selector is a class name or an ID and nothing else.
    static func isName(_ selector: String) -> Bool {
        let bytes = selector.utf8
        guard let first = bytes.first, first == UInt8(ascii: ".") || first == UInt8(ascii: "#"), bytes.count > 1 else { return false }
        // Digits and hyphens at the start have rules of their own.
        guard let start = bytes.dropFirst().first, isLetter(start) || start == UInt8(ascii: "_") else { return false }
        return bytes.dropFirst().allSatisfy { isLetter($0) || (48...57).contains($0) || $0 == UInt8(ascii: "_") || $0 == UInt8(ascii: "-") }
    }

    private static func isLetter(_ byte: UInt8) -> Bool { (65...90).contains(byte) || (97...122).contains(byte) }

    // MARK: The filter

    private static let hashCount = 8

    /// As in the script.
    private static func hashes(_ name: String) -> (UInt32, UInt32) {
        var a: UInt32 = 2_166_136_261, b: UInt32 = 3_339_675_911
        for byte in name.utf8 {
            a = (a ^ UInt32(byte)) &* 16_777_619
            b = (b ^ UInt32(byte)) &* 2_654_435_761
            b ^= b >> 15
        }
        a ^= a >> 13
        return (a, b | 1)
    }

    /// A power of two in size, with 24 bits or more for each name.
    func makeFilter() -> Data {
        var bits = 1 << 13
        while bits < names.count * 24 { bits <<= 1 }
        var bytes = [UInt8](repeating: 0, count: bits / 8)
        for name in names {
            let (a, b) = Self.hashes(name)
            for index in 0..<UInt32(Self.hashCount) {
                let bit = Int(a &+ index &* b) & (bits - 1)
                bytes[bit >> 3] |= 1 << UInt8(bit & 7)
            }
        }
        return Data(bytes)
    }

    static func filter(_ filter: Data, mayContain name: String) -> Bool {
        let (a, b) = hashes(name)
        return (0..<UInt32(hashCount)).allSatisfy { index in
            let bit = Int(a &+ index &* b) & (filter.count * 8 - 1)
            return filter[bit >> 3] & (1 << UInt8(bit & 7)) != 0
        }
    }

    // MARK: The script

    static let handlerName = "hiding"

    func makeScript() -> String {
        Self.source
            .replacingOccurrences(of: "{hashes}", with: String(Self.hashCount))
            .replacingOccurrences(of: "{handler}", with: Self.handlerName)
            .replacingOccurrences(of: "{filter}", with: makeFilter().base64EncodedString())
    }

    /// Runs in a world of its own. The style sheet is the page's, as WebKit has no public way to add
    /// a user's; it comes before any rule of the page's by weight, and is put back when dropped.
    private static let source = #"""
    (() => {
        const filter = Uint8Array.fromBase64
            ? Uint8Array.fromBase64("{filter}")
            : Uint8Array.from(atob("{filter}"), c => c.charCodeAt(0));
        const mask = filter.length * 8 - 1;
        const values = new Set(), ids = new Set(), classes = new Set(), hidden = new Set(), refused = new Set();
        let sheet = null, found = [];

        function mayHide(name) {
            let a = 2166136261, b = 3339675911;
            for (let i = 0; i < name.length; i++) {
                const c = name.charCodeAt(i);
                if (c > 127) return false;
                a = Math.imul(a ^ c, 16777619);
                b = Math.imul(b ^ c, 2654435761);
                b ^= b >>> 15;
            }
            a ^= a >>> 13;
            b |= 1;
            for (let i = 0; i < {hashes}; i++) {
                const bit = (a + Math.imul(i, b)) & mask;
                if (!(filter[bit >> 3] & (1 << (bit & 7)))) return false;
            }
            return true;
        }
        // Forgets everything now and then: some pages make up new names for as long as they are open.
        function isNew(set, value) {
            if (set.has(value)) return false;
            if (set.size >= 20000) set.clear();
            set.add(value);
            return true;
        }
        // As `isName`: the filter knows nothing else, and anything else may not be a selector at all
        // ("md:flex"), which would stop a whole batch, or a broader one than it seems ("x,body").
        const selector = /^[.#][A-Za-z_][A-Za-z0-9_-]*$/;
        function check(name) {
            if (!hidden.has(name) && !refused.has(name) && selector.test(name) && mayHide(name)) found.push(name);
        }
        function look(element) {
            const id = element.id, value = element.getAttribute("class");
            if (id && typeof id === "string" && isNew(ids, id)) check("#" + id);
            if (value && isNew(values, value)) {
                for (const name of value.split(/[ \t\n\f\r]+/)) if (name && isNew(classes, name)) check("." + name);
            }
        }
        function scan(root) {
            if (root.nodeType === 1) look(root);
            if (root.firstElementChild) for (const element of root.querySelectorAll("[class],[id]")) look(element);
        }
        // The IDs, which nothing has, outweigh any selector of the page's.
        const rule = name => name + ":not(#\\ #\\ #\\ #\\ ){display:none!important}";
        function attach() {
            if (hidden.size && !document.adoptedStyleSheets.includes(sheet))
                document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet];
        }
        async function hide() {
            attach();
            if (!found.length) return;
            const names = found;
            found = [];
            sheet ??= new CSSStyleSheet();
            for (const name of names) {
                hidden.add(name);
                sheet.insertRule(rule(name), sheet.cssRules.length);
            }
            attach();
            const listed = new Set(await webkit.messageHandlers["{handler}"].postMessage(names).catch(() => names));
            const wrong = names.filter(name => !listed.has(name));
            if (!wrong.length) return;
            for (const name of wrong) {
                hidden.delete(name);
                isNew(refused, name);
            }
            sheet.replaceSync([...hidden].map(rule).join(""));
        }

        new MutationObserver(records => {
            let last = null;
            for (const record of records) {
                if (record.type === "attributes") { look(record.target); continue; }
                for (const node of record.addedNodes) {
                    // The parser reports what is inside an element as well.
                    if (node.nodeType !== 1 || last?.contains(node)) continue;
                    last = node;
                    scan(node);
                }
            }
            hide();
        }).observe(document, {childList: true, subtree: true, attributes: true, attributeFilter: ["class", "id"]});
        scan(document);
        hide();
    })();
    """#
}

/// The names in use, and the script that goes with them.
final class HidingScript: NSObject, WKScriptMessageHandlerWithReply {
    static let world = WKContentWorld.world(name: "FrameHiding")

    private let names: Set<String>
    private let sparedDomains: Set<String>
    private let sparedPages: [NSRegularExpression]
    private let script: WKUserScript

    /// - Parameter source: `hiding`'s script, which takes a moment to make.
    init(_ hiding: GenericHiding, source: String) {
        names = hiding.names
        sparedDomains = hiding.sparedDomains
        // Written for WebKit, whose syntax is a part of this one's.
        sparedPages = hiding.sparedPages.compactMap { try? NSRegularExpression(pattern: $0, options: .caseInsensitive) }
        script = WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: Self.world)
    }

    func add(to controller: WKUserContentController) {
        controller.addUserScript(script)
        controller.addScriptMessageHandler(self, contentWorld: Self.world, name: GenericHiding.handlerName)
    }

    /// Also needed once a page is done with: WebKit's handler and the controller it is for keep each
    /// other alive.
    static func remove(from controller: WKUserContentController) {
        controller.removeAllUserScripts()
        controller.removeScriptMessageHandler(forName: GenericHiding.handlerName, contentWorld: world)
    }

    /// Whether the lists leave a page alone.
    func spares(_ url: URL?) -> Bool {
        guard let url else { return false }
        if var domain = url.asciiHost?.lowercased()[...] {
            while true {
                if sparedDomains.contains(String(domain)) { return true }
                guard let dot = domain.firstIndex(of: ".") else { break }
                domain = domain[domain.index(after: dot)...]
            }
        }
        let address = url.absoluteString
        let range = NSRange(address.startIndex..., in: address)
        return sparedPages.contains { $0.firstMatch(in: address, range: range) != nil }
    }

    func userContentController(
        _ controller: WKUserContentController, didReceive message: WKScriptMessage
    ) async -> (Any?, String?) {
        // Only ever sent by the script above, but from a process that runs a page's code.
        guard let asked = message.body as? [String], asked.count <= 10_000 else { return (nil, "refused") }
        return (asked.filter(names.contains), nil)
    }
}
