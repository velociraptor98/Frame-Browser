# Frame — Browser Plan

> A small, fast, private web browser for macOS, built on WebKit with ad and tracker blocking built in.

_Status: Draft · Last updated: 2026-11-30_

---

## 1. Vision

Frame is a native Mac browser that stays out of the way. It uses the WebKit engine that already ships with macOS, so it gets Safari-level speed, battery life and security patches. Frame's own work goes into a clean interface and blocking that's on by default.

**One-line pitch:** _(edit me)_ — e.g. "The quiet Mac browser that blocks the junk."

### Goals
- [ ] Feels native, fast and lightweight
- [ ] Ads and trackers blocked out of the box, no setup
- [ ] Private by default: no telemetry, no account required
- [ ] Simple enough for one person to build and maintain

### Non-goals (for now)
- Windows / Linux versions
- A custom rendering engine
- Chrome extension support
- AI features

---

## 2. Design Direction

_Pick one primary direction (and optionally a secondary). Delete the rest._

| Option | Idea | Effort |
|---|---|---|
| Minimal / invisible | Page fills the window; toolbar appears on ⌘L or hover | Low |
| Command-bar first | One keyboard prompt for URLs, search, tabs and actions | Medium |
| Sidebar + spaces | Vertical tabs, separate work/personal spaces | High |
| Search-centric | Opens to search; results and page side by side | Medium |
| Focus / calm | Reader mode, no autoplay, tabs that close themselves after a while | Medium |
| Split view | Two or more pages side by side | Medium |
| Privacy-first | Every tab private unless you let a site remember you | Low |
| Native Mac craft | The most Mac-like browser: menus, Shortcuts, AppleScript | Medium |

**Chosen direction:** Minimal + vertical tab rail, with privacy-first defaults (blocking and link cleaning on; normal cookies kept, so people stay signed in)

### UI notes
- Use Apple's own components and behaviour first; custom drawing only where the system has nothing suitable
- One continuous surface (the system sidebar material) frames the page, which sits in it as a rounded, inset panel
- The left side of the frame is the tab rail: a system sidebar list, fixed at 64 pt and starting below the toolbar's height even while that is away, one favicon per tab, plus New Tab. Hovering an icon shows its close button midway between it and the edge of the row (drawn above the list: a row doesn't take clicks that far out)
- Hovering a favicon also opens a glass card: title, address, copy link, duplicate, close others. Navigation stays in the toolbar; right-click has more
- Moving the pointer to the top edge, or above the rail, grows the top of the frame over the page to show the toolbar; ⌘L and ⌘T do too. The toolbar spans the window; the window buttons are part of it and come and go with it. The page never moves
- Panels floating over the page match its brightness
- _(sketches, references, colors, fonts)_

---

## 3. Feature Roadmap

### Phase 1 — Core browser (MVP) · ~1–2 weekends
- [x] SwiftUI app shell + `WKWebView` wrapper (`NSViewRepresentable`)
- [x] Address bar: detects whether input is a URL or a search
- [x] Default search engine setting (DuckDuckGo / Google / Kagi / custom)
- [x] HTTPS only: every `http://` address is upgraded or refused, local ones included
- [x] Back / forward / reload / stop
- [x] Loading progress indicator
- [x] Basic keyboard shortcuts (⌘L, ⌘R, ⌘[, ⌘])
- [x] Tab model underneath

### Phase 2 — Ad & tracker blocking · ~1 week
- [x] Download filter lists (EasyList, EasyPrivacy, Fanboy’s Annoyances); a copy ships with the app
- [x] Convert Adblock Plus syntax → WebKit JSON (own converter, so no outside licence applies)
- [x] Strict by default, Standard in Settings
- [x] Compile with `WKContentRuleListStore`; cache compiled lists on disk
- [x] Split lists to stay under WebKit's per-list rule limit
- [x] Background updates every day
- [x] Per-site "disable blocking" toggle
- [x] Toolbar shield: blocking on/off for this site (WebKit has no public API for a blocked count)
- [ ] Remove tracking parameters from links (`utm_*`, `fbclid`, `gclid`, …)
- [x] Cookie-banner and annoyance lists (part of Strict)
- [x] Credit filter list authors (in Settings); confirm the licence terms before releasing

### Phase 3 — Daily-driver features · ~1–2 months part-time
- [x] Tabs: create, close, duplicate, switch (⌘T, ⌘W, ⌘1–9, ⌘⇧[ ])
- [x] Favicons (bitmap only, HTTPS only, no cookies)
- [x] Tabs: reorder by dragging
- [ ] Tabs: restore closed tab
- [ ] Private tabs (`WKWebsiteDataStore.nonPersistent()`)
- [ ] History (stored locally, e.g. SwiftData)
- [ ] Bookmarks
- [ ] Downloads manager
- [ ] Find in page, zoom
- [ ] Settings window
- [ ] Per-site permissions (camera, mic, location, notifications)

### Phase 4 — Signature features · TBD
- [ ] Command bar (search tabs, history, bookmarks, actions)
- [ ] _(features specific to the chosen design direction)_
- [ ] Reader mode
- [ ] Split view

### Later / maybe
- [ ] Keychain password autofill (requires Touch ID before filling; never fills automatically)
- [ ] iCloud sync via CloudKit (end-to-end encrypted)
- [ ] Shortcuts / AppleScript support
- [ ] Web extensions (`WKWebExtension`, macOS 15.4+)
- [ ] Scripts that defeat tougher ads and anti-adblock walls (`WKUserScript`)

---

## 4. Technical Architecture

**Stack:** Swift, SwiftUI (+ AppKit where needed), WebKit, SwiftData

```
Frame.app
├── App/              App entry, windows, menus, commands
├── Browser/          Tab model, WKWebView wrapper, navigation delegates
├── AddressBar/       URL vs search detection, suggestions
├── Blocking/         Filter list download, conversion, compile, rule store
├── Storage/          History, bookmarks, settings (SwiftData)
├── Privacy/          Link cleaning, site permissions, private data stores
└── UI/               Toolbar, tab views, settings, shield popover
```

### Key decisions
- **Engine:** System WebKit (security fixes come with macOS updates)
- **Minimum macOS:** 15.4 (built-in HTTPS-first policy; `WKWebExtension` available later)
- **Web view:** `WKWebView` wrapper, not SwiftUI's `WebView` (no pop-up or page-zoom hooks found)
- **Shortcuts:** menu items are never disabled, and Frame's own shortcuts reach the menu before the page (a stale menu or an empty page otherwise swallows them)
- **Window:** an empty system toolbar shapes the window; The system's window buttons stay where macOS puts them while Frame's toolbar shows, and are parked outside the window (not hidden, which would disable Close and Minimize) when it is away. macOS treats the top 40 pt as a place to drag the window by, so `isMovable` is off while the pointer is on the page up there. Frame's toolbar is drawn in the top of the frame. A real toolbar pushed the page down, and hiding it moved or hid the buttons
- **Sidebar:** a sidebar `List`, not `NavigationSplitView`, which came out 144 pt wide despite asking for 84 (the width then)
- **HTTPS only:** WebKit upgrades page loads without fallback, a content rule blocks every `http:`/`ws:` request, and App Transport Security has no exceptions. Each layer alone misses cases (ATS allows localhost and IP addresses). No bypass, so `http://localhost` doesn't open
- **Blocking:** pages wait for the rules, so nothing loads unfiltered. Raise `FilterConverter.version` when its output changes, or cached rules are reused. Compiling proves nothing: one exception that is too broad turns everything off, so tests check a real page
- **Data:** All local; nothing leaves the device by default
- **Distribution:** direct download, notarized; sandboxed from the start so the App Store stays possible

---

## 5. Security & Privacy Principles

- No telemetry, no analytics, no account
- Keep the app's own permissions (entitlements) minimal; consider App Sandbox
- Sign and notarize every build
- If self-updating: use Sparkle, keep signing keys offline/secure
- Treat passwords, updates and extensions as high-risk areas; build them last, carefully
- Users should keep macOS updated (that's how they get WebKit patches)

---

## 6. Distribution & Release

- [ ] Apple Developer account ($99/yr)
- [ ] App name / icon / bundle ID (currently `com.ikistudios.frame`; icon to do)
- [ ] Website / landing page
- [ ] Open source? License? _(MIT / GPL / closed — decide early; note filter list licenses)_
- [ ] Homebrew cask (optional)
- [ ] Changelog

---

## 7. Risks & Open Questions

| Risk / question | Notes |
|---|---|
| Ads on YouTube and similar sites can't be blocked well with WebKit's rule lists | Don't promise it |
| Sites that break or detect ad blockers | Per-site toggle; maintain an allowlist |
| Ongoing maintenance load | Keep scope small; automate list updates |
| WebKit rule-count limits | Split lists; about 185,000 rules in three lists today |
| Some consent walls (accept or pay) still show | Not in the lists; WebKit rules can't run scripts |
| Name "Frame" availability | Check App Store, trademarks, domain |
| _(add more)_ | |

---

## 8. Reference / Inspiration

- Search browser — https://searchbrowser.app (MIT, WebKit-based)
- Apple docs: `WKWebView`, `WKContentRuleList`, `WKWebsiteDataStore`
- EasyList / EasyPrivacy filter lists

---

## 9. Notes

_(scratch space)_
