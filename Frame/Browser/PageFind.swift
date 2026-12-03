import Foundation
import Observation
import WebKit

/// Find in page: every match highlighted, the current one more strongly and scrolled into view.
///
/// A script of Frame's own does the searching, in a world of its own that pages can't see or
/// change, and highlights with the CSS Custom Highlight API, which leaves the page as it was.
/// AppKit's find bar, which WebKit offers to work with, found matches but never showed them.
@Observable
final class PageFind {
    struct Result: Equatable {
        /// 1-based; 0 when there are no matches.
        var index: Int
        var count: Int
        /// There are more than were counted.
        var isCapped: Bool
    }

    enum Action: Equatable {
        case search
        case step(Int)
        /// Takes the highlights away, and selects the current match, as Safari does.
        case close
    }

    private(set) var isShown = false
    var query = ""
    /// `nil` until the page has been searched for what the field has.
    private(set) var result: Result?
    /// Bumped to put the keyboard in the field, with what it has selected.
    private(set) var focusRequest = 0

    @ObservationIgnored weak var webView: WKWebView?
    /// Only the latest answer counts: the page answers in its own time.
    @ObservationIgnored private var generation = 0

    func show() {
        isShown = true
        focusRequest += 1
        if result == nil, !query.isEmpty { search() }
    }

    func hide() {
        guard isShown else { return }
        isShown = false
        Task { await update(.close) }
    }

    /// For what the field has now.
    func search() { Task { await update(.search) } }

    func next() { step(1) }
    func previous() { step(-1) }

    private func step(_ direction: Int) {
        guard !query.isEmpty else { return show() }
        if !isShown { isShown = true }
        Task { await update(.step(direction)) }
    }

    /// What is selected in the page becomes what is searched for.
    func useSelection() async {
        guard let selection = try? await run("selection") as? String else { return }
        let text = selection.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        query = String(text.prefix(200))
        if isShown { search() }
    }

    /// Another page is on screen, without the matches.
    func pageDidChange() {
        generation += 1
        result = nil
    }

    /// The new page is there to be searched.
    func pageDidFinish() {
        if isShown, !query.isEmpty { search() }
    }

    @discardableResult
    func update(_ action: Action) async -> Result? {
        generation += 1
        let current = generation
        let answer: Any?
        switch action {
        case .search where query.isEmpty, .close:
            answer = try? await run("close", select: action == .close)
        case .search:
            answer = try? await run("search", query: query)
        case .step(let direction):
            answer = try? await run("step", query: query, direction: direction)
        }
        guard current == generation else { return result }
        let values = answer as? [String: Any]
        if case .close = action {
            result = nil
        } else if query.isEmpty {
            result = nil
        } else if let values, let count = (values["count"] as? NSNumber)?.intValue, let index = (values["index"] as? NSNumber)?.intValue {
            result = Result(index: index, count: count, isCapped: (values["capped"] as? NSNumber)?.boolValue ?? false)
        }
        return result
    }

    private func run(_ action: String, query: String = "", direction: Int = 1, select: Bool = false) async throws -> Any? {
        guard let webView else { return nil }
        return try await webView.callAsyncJavaScript(
            Self.script, arguments: ["action": action, "query": query, "direction": direction, "select": select],
            in: nil, contentWorld: Self.world)
    }

    static let world = WKContentWorld.world(name: "FrameFind")

    /// Searches the text as it reads: in lower case, with any run of white space as one space, and
    /// never across the edge of a paragraph or a line break. Not what is hidden, nor scripts and
    /// styles, nor inside form fields and frames.
    private static let script = #"""
    const find = globalThis.frameFind ??= (() => {
        const limit = 1000;
        const all = new Highlight(), current = new Highlight();
        current.priority = 1;
        const sheet = new CSSStyleSheet();
        sheet.replaceSync(
            "::highlight(frame-find){background-color:rgba(255,204,0,.45);color:inherit}" +
            "::highlight(frame-find-current){background-color:#ff9632;color:#000}");
        const skipped = new Set(["SCRIPT", "STYLE", "NOSCRIPT", "TEMPLATE", "TEXTAREA", "SELECT", "OPTION", "IFRAME", "OBJECT", "EMBED", "VIDEO", "AUDIO", "CANVAS"]);
        let text = "", nodes = [], offsets = [], stale = true;
        let query = "", ranges = [], index = -1, capped = false;
        new MutationObserver(() => { stale = true; })
            .observe(document, {childList: true, subtree: true, characterData: true, attributes: true});

        const isSpace = c => c <= 32 || c === 160 || (c >= 0x2000 && c <= 0x200a) || c === 0x2028 || c === 0x2029
            || c === 0x202f || c === 0x205f || c === 0x3000 || c === 0xfeff;

        function fold(data, emit, state) {
            const lower = data.toLowerCase(), same = lower.length === data.length;
            for (let i = 0; i < data.length; i++) {
                if (isSpace(data.charCodeAt(i))) {
                    if (!state.space) emit(" ", i);
                    state.space = true;
                } else {
                    let c = same ? lower[i] : data[i].toLowerCase();
                    if (c.length !== 1) c = data[i];
                    emit(c, i);
                    state.space = false;
                }
            }
        }

        function collect() {
            const chars = [], state = {space: true}, blocks = new Map(), shown = new Map();
            nodes = [];
            offsets = [];
            let lastBlock = null;
            const separate = () => {
                if (chars.length && chars[chars.length - 1] !== "\n") { chars.push("\n"); nodes.push(null); offsets.push(0); }
                state.space = true;
            };
            const blockOf = element => {
                let block = blocks.get(element);
                if (block) return block;
                const display = getComputedStyle(element).display;
                block = (display.startsWith("inline") || display === "contents") && element.parentElement
                    ? blockOf(element.parentElement) : element;
                blocks.set(element, block);
                return block;
            };
            const root = document.body ?? document.documentElement;
            if (root) {
                const walker = document.createTreeWalker(root, NodeFilter.SHOW_ELEMENT | NodeFilter.SHOW_TEXT, {
                    acceptNode(node) {
                        if (node.nodeType === Node.TEXT_NODE) return NodeFilter.FILTER_ACCEPT;
                        const tag = node.tagName.toUpperCase();
                        if (skipped.has(tag)) return NodeFilter.FILTER_REJECT;
                        // An element that is only its children has no box of its own.
                        if (!node.checkVisibility() && getComputedStyle(node).display !== "contents") return NodeFilter.FILTER_REJECT;
                        return tag === "BR" ? NodeFilter.FILTER_ACCEPT : NodeFilter.FILTER_SKIP;
                    }
                });
                for (let node = walker.nextNode(); node; node = walker.nextNode()) {
                    if (node.nodeType !== Node.TEXT_NODE) { separate(); continue; }
                    const parent = node.parentElement;
                    if (!parent) continue;
                    let isShown = shown.get(parent);
                    if (isShown === undefined) {
                        isShown = getComputedStyle(parent).visibility === "visible";
                        shown.set(parent, isShown);
                    }
                    if (!isShown) continue;
                    const block = blockOf(parent);
                    if (block !== lastBlock) { separate(); lastBlock = block; }
                    fold(node.data, (c, i) => { chars.push(c); nodes.push(node); offsets.push(i); }, state);
                }
            }
            text = chars.join("");
            stale = false;
        }

        function match(raw) {
            query = raw;
            let needle = "";
            fold(raw, c => { needle += c; }, {space: false});
            if (stale) collect();
            ranges = [];
            capped = false;
            if (!needle.trim()) return;
            for (let at = text.indexOf(needle); at !== -1; at = text.indexOf(needle, at + needle.length)) {
                if (ranges.length === limit) { capped = true; break; }
                const last = at + needle.length - 1;
                const range = new Range();
                range.setStart(nodes[at], offsets[at]);
                range.setEnd(nodes[last], offsets[last] + 1);
                ranges.push(range);
            }
        }

        /// From where the current match was: at it or after (0), after (1) or before (-1). Without
        /// one, the first match not above the window.
        function choose(anchor, mode) {
            if (!ranges.length) { index = -1; return; }
            if (!anchor) {
                index = Math.max(0, ranges.findIndex(range => range.getBoundingClientRect().bottom > 0));
                return;
            }
            const order = range => {
                try { return range.compareBoundaryPoints(Range.START_TO_START, anchor); } catch { return 1; }
            };
            if (mode < 0) {
                const found = ranges.findLastIndex(range => order(range) < 0);
                index = found === -1 ? ranges.length - 1 : found;
            } else {
                const found = ranges.findIndex(range => mode > 0 ? order(range) > 0 : order(range) >= 0);
                index = found === -1 ? 0 : found;
            }
        }

        function paint() {
            all.clear();
            current.clear();
            for (const range of ranges) all.add(range);
            if (index >= 0) current.add(ranges[index]);
            CSS.highlights.set("frame-find", all);
            CSS.highlights.set("frame-find-current", current);
            if (!document.adoptedStyleSheets.includes(sheet)) document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet];
        }

        /// Clear of the find bar at the top, and of the edges.
        function reveal() {
            const range = ranges[index];
            if (!range) return;
            const isInView = box => box.top >= 120 && box.bottom <= innerHeight - 20 && box.left >= 0 && box.right <= innerWidth;
            if (isInView(range.getBoundingClientRect())) return;
            range.startContainer.parentElement?.scrollIntoView({block: "nearest", inline: "nearest", behavior: "instant"});
            const box = range.getBoundingClientRect();
            if (!isInView(box)) scrollBy({top: box.top - innerHeight / 2, behavior: "instant"});
        }

        const state = () => ({index: index + 1, count: ranges.length, capped});

        return {
            search(raw) {
                const anchor = ranges[index];
                match(raw);
                choose(anchor, 0);
                paint();
                reveal();
                return state();
            },
            step(raw, direction) {
                if (stale || raw !== query) {
                    const anchor = ranges[index];
                    match(raw);
                    choose(anchor, direction);
                } else if (ranges.length) {
                    index = (index + direction + ranges.length) % ranges.length;
                }
                paint();
                reveal();
                return state();
            },
            close(raw, direction, select) {
                const range = ranges[index];
                all.clear();
                current.clear();
                CSS.highlights.delete("frame-find");
                CSS.highlights.delete("frame-find-current");
                ranges = [];
                index = -1;
                query = "";
                if (select && range) {
                    const selection = getSelection();
                    selection.removeAllRanges();
                    selection.addRange(range);
                }
                return state();
            },
            selection() { return getSelection()?.toString() ?? ""; },
        };
    })();
    return find[action](query, direction, select);
    """#
}
