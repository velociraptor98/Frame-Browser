import Foundation

/// Turns Adblock Plus filter lists into WebKit content-blocker rules.
///
/// WebKit's rules are less expressive, so what can't be represented faithfully is left out:
/// scriptlets, procedural selectors, redirects, header and CSP rules, and complex regular
/// expressions. A dropped rule never turns into a broader one.
nonisolated struct FilterConverter {
    /// Part of the cache key. Raise it whenever the output changes.
    static let version = 5
    /// WebKit accepts 150,000 rules per list.
    static let maximumRules = 140_000

    struct Output: Sendable {
        /// JSON rule lists, all of which must be installed.
        var lists: [String] = []
        /// What a script hides instead of rules.
        var hiding = GenericHiding()
        var ruleCount = 0
        var skipped = 0
    }

    static func convert(_ texts: [String], maximumRules: Int = maximumRules) -> Output {
        var converter = FilterConverter()
        for text in texts {
            for line in text.utf8.split(whereSeparator: { $0 == 10 || $0 == 13 }) {
                converter.add(String(Substring(line)).trimmingCharacters(in: .whitespaces))
            }
        }
        return converter.output(maximumRules: maximumRules)
    }

    // MARK: Collected rules

    // WebKit's "ignore previous rules" only reaches back within one list, so order matters.
    private var blocks: [String] = []
    /// Pop-up and whole-page blocks, which come after the rule that spares those by default.
    private var navigationBlocks: [String] = []
    private var exceptions: [String] = []
    private var importantBlocks: [String] = []
    /// Turns off every rule for a page.
    private var pageExceptions: [String] = []
    private var hidingExceptions: [String] = []
    private var genericHidingExceptions: [String] = []

    private var sparedDomains: Set<String> = []
    private var sparedPages: [String] = []

    private var genericSelectors: [(selector: String, excluded: [String])] = []
    private var specificSelectors: [(selector: String, domains: [String])] = []
    /// Selector → domains it must not apply to; an empty list means everywhere.
    private var selectorExceptions: [String: [String]] = [:]
    private var skipped = 0

    private mutating func add(_ line: String) {
        guard let first = line.utf8.first, first != UInt8(ascii: "!"), first != UInt8(ascii: "[") else { return }
        if let marker = Self.hidingMarker(in: line) {
            addHiding(line, marker)
        } else {
            addNetwork(line)
        }
    }

    private mutating func output(maximumRules: Int) -> Output {
        // Whole-page loads and pop-ups are spared unless a rule names them.
        let spareNavigations = [
            #"{"trigger":{"url-filter":".*","resource-type":["document"],"load-context":["top-frame"]},"action":{"type":"ignore-previous-rules"}}"#,
            #"{"trigger":{"url-filter":".*","resource-type":["popup"]},"action":{"type":"ignore-previous-rules"}}"#,
        ]
        let tail = spareNavigations + navigationBlocks + exceptions + importantBlocks + pageExceptions

        var result = Output(skipped: skipped)
        result.hiding = GenericHiding(
            names: Set(genericSelectors.filter(isLookedUp).map(\.selector)),
            sparedDomains: sparedDomains, sparedPages: sparedPages)
        func emit(_ rules: [String]) {
            result.lists.append("[" + rules.joined(separator: ",\n") + "]")
            result.ruleCount += rules.count
        }
        var blockChunks = Self.chunks(blocks, of: maximumRules - tail.count)
        if blockChunks.isEmpty, !navigationBlocks.isEmpty || !importantBlocks.isEmpty { blockChunks = [[]] }
        for chunk in blockChunks { emit(chunk + tail) }

        let genericTail = genericHidingExceptions + hidingExceptions + pageExceptions
        for chunk in Self.chunks(genericHiding(), of: maximumRules - genericTail.count) { emit(chunk + genericTail) }
        let specificTail = hidingExceptions + pageExceptions
        for chunk in Self.chunks(specificHiding(), of: maximumRules - specificTail.count) { emit(chunk + specificTail) }
        return result
    }

    private static func chunks(_ rules: [String], of size: Int) -> [[String]] {
        guard size > 0, !rules.isEmpty else { return [] }
        return stride(from: 0, to: rules.count, by: size).map { Array(rules[$0..<min($0 + size, rules.count)]) }
    }

    // MARK: Element hiding

    private static func hidingMarker(in line: String) -> (start: String.Index, end: String.Index, kind: String)? {
        let utf8 = line.utf8
        var search = utf8.startIndex
        while let start = utf8[search...].firstIndex(of: UInt8(ascii: "#")) {
            var end = utf8.index(after: start)
            while end < utf8.endIndex, "@?$%".utf8.contains(utf8[end]) { end = utf8.index(after: end) }
            if end < utf8.endIndex, utf8[end] == UInt8(ascii: "#") {
                end = utf8.index(after: end)
                return (start, end, String(line[start..<end]))
            }
            search = end
        }
        return nil
    }

    private static let unsupportedSelectorParts = [
        ":-abp-", ":has-text(", ":contains(", ":style(", ":matches-", ":upward(", ":remove(", ":xpath(",
        ":nth-ancestor(", ":min-text-length(", ":watch-attr(", ":others(", ":if(", ":if-not(", "+js(",
    ]

    private mutating func addHiding(_ line: String, _ marker: (start: String.Index, end: String.Index, kind: String)) {
        let selector = line[marker.end...].trimmingCharacters(in: .whitespaces)
        guard marker.kind == "##" || marker.kind == "#@#",
              !selector.isEmpty, !selector.hasPrefix("^"),
              !Self.unsupportedSelectorParts.contains(where: selector.contains)
        else { skipped += 1; return }

        let names = line[..<marker.start].split(separator: ",")
        var included: [String] = [], excluded: [String] = []
        for name in names {
            let negated = name.hasPrefix("~")
            guard let domain = Self.domain(negated ? name.dropFirst() : name) else { skipped += 1; continue }
            if negated { excluded.append(domain) } else { included.append(domain) }
        }
        let wantsDomains = names.contains { !$0.hasPrefix("~") }

        if marker.kind == "#@#" {
            if names.isEmpty {
                selectorExceptions[selector] = []
            } else if !included.isEmpty, selectorExceptions[selector]?.isEmpty != true {
                selectorExceptions[selector, default: []] += included
            }
        } else if wantsDomains {
            // Don't widen a rule whose domains couldn't be understood.
            if !included.isEmpty { specificSelectors.append((selector, included)) }
        } else {
            guard excluded.count == names.count else { return }
            genericSelectors.append((selector, excluded))
        }
    }

    /// Whether the script can hide it: the same name everywhere, without exceptions.
    private func isLookedUp(_ rule: (selector: String, excluded: [String])) -> Bool {
        rule.excluded.isEmpty && selectorExceptions[rule.selector] == nil && GenericHiding.isName(rule.selector)
    }

    private func genericHiding() -> [String] {
        genericSelectors.compactMap { rule in
            if isLookedUp(rule) { return nil }
            var excluded = rule.excluded
            if let exceptions = selectorExceptions[rule.selector] {
                if exceptions.isEmpty { return nil }
                excluded += exceptions
            }
            // Not in frames, each of which would have to match all of them.
            return Self.hide(rule.selector, #","load-context":["top-frame"]"# + Self.condition(excluded, include: false))
        }
    }

    private func specificHiding() -> [String] {
        specificSelectors.compactMap { rule in
            var domains = rule.domains
            if let exceptions = selectorExceptions[rule.selector] {
                if exceptions.isEmpty { return nil }
                domains.removeAll(where: exceptions.contains)
                if domains.isEmpty { return nil }
            }
            return Self.hide(rule.selector, Self.condition(domains, include: true))
        }
    }

    private static func hide(_ selector: String, _ condition: String) -> String {
        #"{"trigger":{"url-filter":".*","resource-type":["document"]\#(condition)},"action":{"type":"css-display-none","selector":\#(quoted(selector))}}"#
    }

    // MARK: Network rules

    private mutating func addNetwork(_ line: String) {
        var pattern = Substring(line)
        let isException = pattern.hasPrefix("@@")
        if isException { pattern = pattern.dropFirst(2) }

        let isRegex = pattern.hasPrefix("/") && pattern.count > 2
            && (pattern.hasSuffix("/") || pattern.contains("/$"))
        var options = Options()
        if !(isRegex && pattern.hasSuffix("/")), let dollar = pattern.lastIndex(of: "$") {
            guard let parsed = Options(pattern[pattern.index(after: dollar)...]) else { skipped += 1; return }
            options = parsed
            pattern = pattern[..<dollar]
        }

        let filter: String?
        if isRegex, pattern.hasPrefix("/"), pattern.hasSuffix("/"), pattern.count > 2 {
            filter = Self.webKitRegex(pattern.dropFirst().dropLast())
        } else {
            filter = Self.urlFilter(pattern)
        }
        guard let filter else { skipped += 1; return }

        // An exception must never apply everywhere.
        if isException, filter == ".*", options.domains.isEmpty { skipped += 1; return }

        if isException, options.isPageWide {
            // These describe pages, so their pattern is matched against the page's address. WebKit
            // can't test that and a list of domains together.
            let page: String
            if filter == ".*" {
                page = Self.condition(options.domains, include: true)
            } else if options.domains.isEmpty, options.excludedDomains.isEmpty {
                page = #","if-top-url":[\#(Self.quoted(filter))]"#
            } else { skipped += 1; return }
            let rule = #"{"trigger":{"url-filter":".*"\#(page)},"action":{"type":"ignore-previous-rules"}}"#
            if filter == ".*" {
                for domain in options.domains {
                    if domain.hasSuffix(".*") { sparedPages.append(Self.address(of: domain)) } else { sparedDomains.insert(domain) }
                }
            } else { sparedPages.append(filter) }
            if options.document { pageExceptions.append(rule) }
            if options.elementHide { hidingExceptions.append(rule) }
            if options.genericHide { genericHidingExceptions.append(rule) }
            if options.types.isEmpty && !options.popup { return }
        }

        let condition = Self.condition(
            options.domains.isEmpty ? options.excludedDomains : options.domains, include: !options.domains.isEmpty)
        func rule(_ types: String, _ context: String = "") -> String {
            let matchCase = options.matchCase ? #","url-filter-is-case-sensitive":true"# : ""
            let party = options.party.map { #","load-type":["\#($0)"]"# } ?? ""
            let action = isException ? "ignore-previous-rules" : "block"
            return #"{"trigger":{"url-filter":\#(Self.quoted(filter))\#(matchCase)\#(types)\#(party)\#(context)\#(condition)},"action":{"type":"\#(action)"}}"#
        }

        let isTyped = !options.types.isEmpty || !options.excludedTypes.isEmpty
        let namesOnlyNavigations = options.popup || options.document || options.isPageWide
        if isTyped || !namesOnlyNavigations {
            let typed = rule(options.resourceTypes(listAll: isException || options.important, wholePages: isException))
            if isException {
                exceptions.append(typed)
            } else if options.important {
                importantBlocks.append(typed)
            } else {
                blocks.append(typed)
            }
        }
        if options.popup {
            let popup = rule(#","resource-type":["popup"]"#)
            if isException { exceptions.append(popup) } else { navigationBlocks.append(popup) }
        }
        if options.document, !isException {
            navigationBlocks.append(rule(#","resource-type":["document"]"#, #","load-context":["top-frame"]"#))
        }
    }

    /// The part of a rule after `$`. `nil` when it asks for something WebKit can't do.
    private struct Options {
        var types: Set<String> = []
        var excludedTypes: Set<String> = []
        var party: String?
        var domains: [String] = []
        var excludedDomains: [String] = []
        var matchCase = false
        var important = false
        var popup = false
        var document = false
        var elementHide = false
        var genericHide = false

        var isPageWide: Bool { document || elementHide || genericHide }

        init() {}

        init?(_ text: Substring) {
            guard !text.isEmpty else { return nil }
            for option in text.split(separator: ",") {
                let negated = option.hasPrefix("~")
                let name = (negated ? option.dropFirst() : option).lowercased()
                if name.hasPrefix("domain=") || name.hasPrefix("from=") {
                    guard !negated, readDomains(name[name.index(after: name.firstIndex(of: "=")!)...]) else { return nil }
                } else if let type = Self.typeNames[name] {
                    // Nothing in WebKit corresponds to plug-in content.
                    if type.isEmpty { if !negated { excludedTypes.insert("") } ; continue }
                    if negated { excludedTypes.formUnion(type) } else { types.formUnion(type) }
                } else {
                    switch (name, negated) {
                    case ("third-party", false), ("3p", false), ("first-party", true), ("1p", true): party = "third-party"
                    case ("third-party", true), ("3p", true), ("first-party", false), ("1p", false): party = "first-party"
                    case ("match-case", false): matchCase = true
                    case ("important", false): important = true
                    case ("popup", false): popup = true
                    case ("document", false), ("doc", false): document = true
                    case ("all", false): popup = true; document = true; types = Self.allTypes
                    case ("elemhide", false), ("ehide", false): elementHide = true
                    case ("generichide", false), ("ghide", false): genericHide = true
                    case ("document", true), ("doc", true), ("popup", true): break // never included by default
                    default: return nil
                    }
                }
            }
            // A rule only for plug-in content, which no longer exists.
            if excludedTypes.remove("") != nil, types.isEmpty { return nil }
            if !types.isEmpty { types.subtract(excludedTypes); if types.isEmpty { return nil } }
        }

        private mutating func readDomains(_ list: Substring) -> Bool {
            for name in list.split(separator: "|") {
                let negated = name.hasPrefix("~")
                guard let domain = FilterConverter.domain(negated ? name.dropFirst() : name) else {
                    if negated { return false } // ignoring it would widen the rule
                    continue
                }
                if negated { excludedDomains.append(domain) } else { domains.append(domain) }
            }
            return !(domains.isEmpty && excludedDomains.isEmpty)
        }

        /// An empty result means every type, which keeps the common case small.
        func resourceTypes(listAll: Bool, wholePages: Bool) -> String {
            var list = types
            if list.isEmpty {
                if excludedTypes.isEmpty, !listAll { return "" }
                list = Self.allTypes.subtracting(excludedTypes)
                if listAll, !wholePages { list.remove("document") } // it would include the page itself
            }
            return #","resource-type":["# + list.sorted().map { "\"\($0)\"" }.joined(separator: ",") + "]"
        }

        static let typeNames: [String: Set<String>] = [
            "script": ["script"], "image": ["image", "svg-document"], "stylesheet": ["style-sheet"], "css": ["style-sheet"],
            "font": ["font"], "media": ["media"], "xmlhttprequest": ["fetch"], "xhr": ["fetch"],
            "websocket": ["websocket"], "ping": ["ping"], "beacon": ["ping"], "other": ["other"],
            "subdocument": ["document"], "frame": ["document"], "object": [], "object-subrequest": [],
        ]
        static let allTypes = Set(typeNames.values.joined())
    }

    // MARK: Pieces of a rule

    /// `nil` for anything WebKit can't match, such as non-ASCII addresses.
    static func urlFilter(_ pattern: Substring) -> String? {
        var body = pattern
        var result = ""
        if body.hasPrefix("||") {
            body = body.dropFirst(2)
            result = #"^[^:]+://+([^:/]+\.)?"#
        } else if body.hasPrefix("|") {
            body = body.dropFirst()
            result = "^"
        }
        var anchoredEnd = false
        if body.hasSuffix("|") {
            body = body.dropLast()
            anchoredEnd = true
        }
        if result == "^" || result.isEmpty { while body.hasPrefix("*") { body = body.dropFirst(); result = "" } }
        while body.hasSuffix("*") { body = body.dropLast(); anchoredEnd = false }
        guard !body.isEmpty else { return result.isEmpty && !anchoredEnd ? ".*" : nil }

        // A separator at the end also matches the end of the address. Right after a host that
        // can't happen: an address always has at least a "/" there.
        let mayEndAddress = body.hasSuffix("^") && !(pattern.hasPrefix("||") && !body.contains("/"))
        if mayEndAddress { body = body.dropLast() }

        for byte in body.utf8 {
            switch byte {
            case UInt8(ascii: "*"): result += ".*"
            case UInt8(ascii: "^"): result += "[^a-zA-Z0-9_.%-]"
            case UInt8(ascii: "."), UInt8(ascii: "+"), UInt8(ascii: "?"), UInt8(ascii: "$"), UInt8(ascii: "{"), UInt8(ascii: "}"),
                 UInt8(ascii: "("), UInt8(ascii: ")"), UInt8(ascii: "|"), UInt8(ascii: "["), UInt8(ascii: "]"), UInt8(ascii: "\\"):
                result += "\\" + String(UnicodeScalar(byte))
            case 33...126: result.unicodeScalars.append(UnicodeScalar(byte))
            default: return nil
            }
        }
        if mayEndAddress { result += "([^a-zA-Z0-9_.%-].*)?$" } else if anchoredEnd { result += "$" }
        return result
    }

    /// Accepts the subset of regular expressions WebKit understands.
    static func webKitRegex(_ source: Substring) -> String? {
        let text = source.replacingOccurrences(of: #"\/"#, with: "/")
            .replacingOccurrences(of: #"\d"#, with: "[0-9]")
            .replacingOccurrences(of: #"\w"#, with: "[a-zA-Z0-9_]")
        guard text.allSatisfy({ $0.isASCII }), !text.contains("|"), !text.contains("{"), !text.contains("(?"),
              !text.contains("[["), !text.contains("*?"), !text.contains("+?")
        else { return nil }
        var escaped = false
        for character in text {
            if escaped, character.isLetter || character.isNumber { return nil } // \b, \s, back-references
            escaped = !escaped && character == "\\"
        }
        return text
    }

    /// A lowercase ASCII domain, possibly ending in `.*` (any ending), or `nil`.
    private static func domain(_ name: Substring) -> String? {
        let name = name.trimmingCharacters(in: .whitespaces).lowercased()
        let valid = { (text: String) in
            !text.isEmpty && text.utf8.allSatisfy {
                (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 46 || $0 == 95
            }
        }
        if name.hasSuffix(".*") { return valid(String(name.dropLast(2))) ? name : nil }
        if valid(name) { return name }
        guard !name.contains("*"), !name.contains("/"), let host = URL(string: "https://" + name)?.asciiHost, valid(host) else { return nil }
        return host
    }

    private static func condition(_ domains: [String], include: Bool) -> String {
        guard !domains.isEmpty else { return "" }
        // "site.*" can only be written as an address pattern, and the two forms can't be mixed.
        if domains.contains(where: { $0.hasSuffix(".*") }) {
            return #",""# + (include ? "if" : "unless") + #"-top-url":["# + domains.map { quoted(address(of: $0)) }.joined(separator: ",") + "]"
        }
        return #",""# + (include ? "if" : "unless") + #"-domain":["# + domains.map { "\"*\($0)\"" }.joined(separator: ",") + "]"
    }

    /// A domain as a pattern for addresses.
    private static func address(of domain: String) -> String {
        let escape = { (text: Substring) in text.replacingOccurrences(of: ".", with: #"\."#) }
        return domain.hasSuffix(".*")
            ? #"^[^:]+://+([^:/]+\.)?"# + escape(domain.dropLast(2)) + #"\.[^:/]+[:/]"#
            : #"^[^:]+://+([^:/]+\.)?"# + escape(domain[...]) + "[:/]"
    }

    private static func quoted(_ text: String) -> String {
        var result = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": result += "\\\""
            case "\\": result += "\\\\"
            case _ where scalar.value < 32: result += " "
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result + "\""
    }
}
