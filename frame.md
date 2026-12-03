# Frame — Browser Plan

> A small, fast, private web browser for macOS, built on WebKit with ad and tracker blocking built in.

_Status: Draft · Last updated: 2026-12-01_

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
- `Design/sections_bookmark.html` is the current reference for sections, saved tabs and start pages. It unpacks into pages of plain HTML, so sizes, colours, symbols and strokes come from its source. `Design/sections.pdf` has the rest as pictures: pages 1–6 the toolbar, address list and tab preview (its start page is superseded). How things move came from an earlier `animations.html` and is in `Frame/UI/Motion.swift` (off with Reduce Motion); sizes and colours are in `Frame/UI/Style.swift`. The design is dark only, so the light colours are Frame's own counterparts
- The app icon is cut from a picture of the logo (`C3 · Terracotta brush stroke`). Each section's stroke was drawn by WebKit from the design's SVG, on a clear background, as its filters can't be drawn here; it is shown at part strength, and `StartLayout` places it
- Not built yet from the design: pinned tabs, search suggestions, history and open tabs in the address list, the privacy report (the shield turns blocking off for a site), and Mute in the tab preview (WebKit has no public way to mute a page)
- The tab rail is a 56 pt rounded panel: the current section's symbol and a dot per section on top, then a 40 pt button per tab of the current section. Hovering one shows its close button beside the icon, with equal gaps, and, after half a second, a preview with an arrow to the tab: title, address, copy link, and a bookmark that saves the page. Duplicate and Close Others are in the right-click menu
- Sections are Personal, Work, Reading and Side project, each with a symbol (drawn in `SymbolShape`) and a tint. Hovering a dot lists that section's tabs in a card; a dot in the section's tint marks its current tab, so that it never looks hovered or selected. ⌘1–4 switch sections; ⇧⌘\ opens the current one's card for the keyboard (arrows, Return, ⌘W, ⌘1–4, Escape). ⌘T with a card open makes a tab in its section, as the card says. Tabs move by dragging onto a dot, from the right-click menu or the Tab menu
- Split view: dragging a tab from the rail onto the page shows it beside the tab on display, on the half where it is dropped; it takes the place of a tab already on that side, or swaps sides with its partner. The two stay a pair, one block in the rail, until either closes, leaves the section, or Exit Split View (right-click or the Tab menu). Picking another tab shows it alone; picking either half brings the pair back. Always half and half. The toolbar acts on the side last clicked, which has an outline in the accent colour
- The toolbar, window buttons included, is a card that floats over the page when the pointer reaches the top edge; ⌘L shows it too. The page never moves
- Saved tabs are Frame's bookmarks. ⌘D or the bookmark in a tab's preview keeps the page in the tab's section; ⌘D only ever saves, and answers by showing the preview for two seconds. Each section's start page shows its own: Personal as tiles, Work and Side project as rows, Reading as cards with the newest first. The design doesn't say how Side project looks when filled. They open in the empty tab, or in a new one with ⌘; the right-click menu moves and removes them
- An empty tab shows its section's start page. Typing there goes to the toolbar's address field, which has the keyboard all along and appears around what is typed. Moving the keyboard between two fields lost keys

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
- [x] Remove tracking parameters from links (`utm_*`, `fbclid`, `gclid`, …), except on sites with blocking off
- [x] Cookie-banner and annoyance lists (part of Strict)
- [x] Credit filter list authors (in Settings); confirm the licence terms before releasing

### Phase 3 — Daily-driver features · ~1–2 months part-time
- [x] Tabs: create, close, duplicate, switch (⌘T, ⌘W, ⌘⇧[ ], ⌃⇥ and ⌃⇧⇥ within the section)
- [x] Favicons (bitmap only, HTTPS only, no cookies)
- [x] Tabs: reorder by dragging
- [x] Sections: four per window (⌘1–4), each with its own tabs
- [ ] Sections: renaming, and keeping tabs after the window closes
- [ ] Tabs: restore closed tab
- [x] Private windows (⇧⌘N), each with a store of its own in memory
- [x] Clear browsing data: by time, by site, or everything
- [ ] History (stored locally, e.g. SwiftData)
- [x] Saved tabs, per section (Frame's bookmarks)
- [ ] Saved tabs: renaming, reordering, import and export
- [x] Downloads: the list beside the rail, stop, try again, show in Finder
- [ ] Downloads: a list kept after quitting, choosing where files go
- [x] Find in page (⌘F, ⌘G, ⇧⌘G, ⌘E)
- [ ] Zoom
- [x] Settings window (search engine, blocking, browsing data)
- [ ] Per-site permissions (camera, mic, location, notifications)

### Phase 4 — Signature features · TBD
- [ ] Command bar (search tabs, history, bookmarks, actions)
- [ ] _(features specific to the chosen design direction)_
- [ ] Reader mode
- [x] Split view: two tabs side by side
- [ ] Split view: resizing, and more than two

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
- **Window:** an empty system toolbar shapes the window and makes the title bar tall enough to hold the buttons where Frame's toolbar has them. They are the system's own, moved there, and parked outside the window (not hidden or transparent, which would disable Close and Minimize; moved at once, without animation, once the sliding toolbar has reached them) while the toolbar is away. macOS puts them back when it lays out the title bar, so they are checked again afterwards. It also treats the top of the window as a place to drag it by, so `isMovable` is off while the pointer is on a tab or the page up there. In full screen the system toolbar is taken away, as macOS would show it in a window of its own, 66 pt tall and over everything at the top; it comes back once full screen has ended (sooner, and macOS hides it). macOS's menu and title bar still come down when the pointer hits the top edge, which counts as the pointer being at the top
- **Sidebar:** drawn by Frame. A sidebar `List` can't be given the design's sizes, ignores clicks in the outer part of a row, and keeps closed tabs around
- **Split view:** pairs belong to the section (`TabPair`), and the selected tab is the side with the keyboard. Each side's container is keyed by its tab: keyed by place, the side on its way out got one more update and took back the web view the other side had just shown, leaving the page out of the window. A click in a web view makes it first responder, which selects its tab (`FrameWebView`)
- **Sections:** always four, owned by the window (`TabSection`). The current one always has a tab; others may be empty. Closing a section's last tab returns to the section used before, and closes the window only if no other section holds a page. A page can't move the user to another section: pop-ups stay in their opener's, and a page alone in the current one can't close itself. A tab that moves is cut off from its opener
- **HTTPS only:** WebKit upgrades page loads without fallback, a content rule blocks every `http:`/`ws:` request, and App Transport Security has no exceptions. Each layer alone misses cases (ATS allows localhost and IP addresses). No bypass, so `http://localhost` doesn't open
- **Blocking:** pages wait for the rules, so nothing loads unfiltered; if the lists fail, only once the user agrees. Rules are the tab's, not the page's, so those for a site without blocking are only dropped once it answers, or the page before it could shed its own. Raise `FilterConverter.version` when its output changes, or cached rules are reused. Compiling proves nothing: one exception that is too broad turns everything off, so tests check a real page
- **Hiding:** the ~39,000 plain class names and IDs hidden on every page are looked up by a script in a world of its own (`GenericHiding`), not matched by rules, which cost each page 40 ms and each frame 20. It hides at once and respects the lists' exempted pages. Two things rules do and it doesn't: reach into shadow DOM, and beat an inline `!important` (neither came up on 23 sites). The remaining general rules apply to the page only, not to frames
- **Data:** All local; nothing leaves the device by default. Every tab is made from a `BrowsingContext`, which owns the data store, the session for icons and the site exceptions. Normal windows share one (`BrowsingProfile`); each private window has its own, and nothing else may keep it
- **Saved tabs:** one property list (`SavedTabs`), shared by all windows, with the icons Frame had already decoded, made into PNGs again. Only `https:` addresses, without any name or password in them, and only once the page is on screen, as its title belongs to the page before until then. A file that can't be read is set aside, not overwritten. Clearing browsing data leaves them alone. Private windows show them but can't add to them
- **Link cleaning:** `LinkCleaner` drops only names used for tracking and nothing else, and leaves affiliate codes alone. What the user opens is cleaned before it shows; a page's link or redirect is cancelled and loaded again without them, as WebKit can't change a navigation. Not for forms that send data, history, or moves within a page. A site that puts the parameters back by itself keeps them, so it can't loop
- **Find in page:** Frame's own bar (`FindBar`), over the page's top right corner, below the title bar. `PageFind` searches with a script in a world of its own, which pages can't see, and highlights with the CSS Custom Highlight API (every match yellow, the current one orange), which leaves the page as it was. The text is searched as it reads: any case, white space as one space, not across paragraphs or line breaks, not what is hidden, nor scripts, fields or frames. Up to 1,000 matches. Closing selects the current match. Not AppKit's `NSTextFinder`: WebKit found matches for it, but it never showed or selected them. ⌘F goes to the page first, as in Safari
- **Other apps:** a link to another app asks first, only from the page itself. File sharing (`smb:`, `afp:`, `ftp:` …) and anything Finder would open are refused: Finder would connect to the server and may send it the Mac's sign-in
- **Downloads:** WebKit writes to `name.part` in the Downloads folder, and Frame gives the file its name once whole, so half a file never passes for one. Names are cleaned of folders, leading dots and invisible characters (one can turn `fdp.exe` into what reads as `exe.pdf`). Finished files get the quarantine mark, so Gatekeeper checks them; a private window's leave out the addresses, which macOS logs. Frame never opens one by itself. Only what the user asked for downloads without asking: an address they opened, or a link they clicked in the page itself. That goes with the one navigation and never carries over to a later one. A script's click doesn't count: WebKit gives it no mouse button. Anything else a page starts is asked about file by file, never for the page as a whole, and not again once the user says no (`DownloadLimiter`); a tab out of sight can't ask. Frames can't download at all, even when clicked. `data:` is allowed for a file, as pages save what they make that way. The list is in memory: normal windows share one, which survives clearing everything (it empties); a private window's stops its downloads when it closes. Quitting asks while any are running
- **Clearing:** WebKit's "remove all" leaves HSTS, alternative services and tracking-prevention records, and its default store can't be deleted. So Frame has a store of its own, and clearing everything starts another and deletes the old one. WebKit may refuse while it holds on to finished pages; Frame tries again every five minutes and at launch. The default store, used until December 2026, stays (cookies copied) until everything is cleared; its files go at the next launch
- **Memory:** four things in Apple's frameworks keep objects forever unless avoided, and the `leaks` tool sees none of them, so count objects with `heap` over repeated use. A script message handler and its controller hold each other until the handler is removed (`HidingScript.remove`). `URLSession.bytes` leaks its task unless read to the end, even when cancelled (hence `LimitedDownload`). A `URLSession` stays until it is invalidated, so `IconSession` does that once nothing uses it. Replacing a page with `about:blank` just before its web view goes leaks its history entry. SwiftUI also keeps a state's previous value, so `@State` never holds a tab, and it makes `BrowserView` more often than it shows it, so the browser is made lazily. The asset catalog keeps every picture it has shown, so the start pages' strokes (14 MB each, decoded) are plain files that `Stroke` loads and lets go once no start page shows them
- **Testing:** the app and its tests share a container with the Frame in use. Pass another bundle identifier to keep them apart: `PRODUCT_BUNDLE_IDENTIFIER='com.ikistudios.frame.dev.$(TARGET_NAME)'`
- **Distribution:** direct download, notarized; sandboxed from the start so the App Store stays possible

---

## 5. Security & Privacy Principles

- No telemetry, no analytics, no account
- The address shown is that of the page on screen, not what WebKit reports while something else loads: otherwise a page can appear under any site's name. What the user typed shows at once, without a lock (`PagePolicy`)
- Files a server marks as attachments are never shown as pages
- Dialogs can be silenced after the first; other apps open only after asking, and not on Return
- Icons are the one kind of web content decoded in Frame's own process: few formats, limited size. Frame fetches them itself, as Safari would name itself, but without the blocking rules
- Private windows leave nothing on disk; the Window menu doesn't show their page titles
- Camera, microphone and location are always refused
- Nothing about open windows is saved by macOS (page titles, window pictures)
- Release builds have no debugging entitlement
- Still missing: Global Privacy Control (macOS 27); a signing certificate (an ad-hoc build asks for the keychain again after each rebuild)
- Keep the app's own permissions (entitlements) minimal; consider App Sandbox
- Sign and notarize every build
- If self-updating: use Sparkle, keep signing keys offline/secure
- Treat passwords, updates and extensions as high-risk areas; build them last, carefully
- Users should keep macOS updated (that's how they get WebKit patches)

---

## 6. Distribution & Release

- [ ] Apple Developer account ($99/yr)
- [ ] App name / icon / bundle ID (currently `com.ikistudios.frame`)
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
