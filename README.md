# Frame

A small, private web browser for macOS, built on WebKit, with ads and trackers blocked from the first page.

![Frame showing a Wikipedia article, with the tab rail on the left and the toolbar down from the top edge](docs/screenshots/browsing.png)

| | |
|---|---|
| ![A section's start page, with its saved tabs](docs/screenshots/start-page.png) | ![Two tabs side by side in a split](docs/screenshots/split-view.png) |
| Start page with a section's saved tabs | Two tabs in a split |
| ![Web Inspector attached under a page](docs/screenshots/web-inspector.png) | |
| Web Inspector, from the right-click menu | |

## What's there

**Browsing**
- [x] WebKit engine; sites treat Frame as Safari
- [x] Vertical tab rail, with the page's title in a card on hover
- [x] Toolbar that comes down at the top edge or with ⌘L: back, forward, address, reload, blocking
- [x] Address bar that tells addresses from searches; DuckDuckGo, Google, Kagi or a custom engine
- [x] Four sections of tabs (Personal, Work, Reading, Side project), ⌘1–⌘4, with a list of a section's tabs on ⇧⌘\
- [x] Drag a tab onto a section's dot to move it there
- [x] Saved tabs for each section, on its start page (⌘D)
- [x] Split view: drag a tab onto the page to show two side by side
- [x] Next and previous tab with ⇧⌘] ⇧⌘[ or ⌃⇥ ⌃⇧⇥
- [x] Full-screen video and page elements
- [x] Web Inspector: right-click a page and choose Inspect Element

**Privacy and security**
- [x] Ad and tracker blocking on by default: EasyList and EasyPrivacy, plus Fanboy's Annoyances in Strict
- [x] Filter lists updated daily, and blocking can be turned off for one site
- [x] HTTPS only, with no exceptions, local addresses included
- [x] Private windows (⇧⌘N) that keep nothing once closed
- [x] Clear browsing data by time range, or one site's data at a time
- [x] Pop-ups only from a click; a page's run of dialogs can be stopped
- [x] Links that open another app ask first

**Not yet**
- [ ] Downloads
- [ ] Tabs restored after quitting
- [ ] History
- [ ] Per-site permissions (camera, microphone, location are denied for now)

## Benchmarks

Measured on 30 November 2026: Apple M5, 24 GB, macOS 27.2.1, Frame Release build. Bold is best.

| | Frame | Chrome 158 | Helium 0.22 |
|---|---|---|---|
| Launch to window, warm | **0.34 s** | 0.38 s | 0.36 s |
| Memory, blank | **74 MB** | 198 MB | 333 MB |
| Memory, 1 tab | **197 MB** | 286 MB | 482 MB |
| Memory, 5 tabs | **790 MB** | 970 MB | 1,275 MB |
| Memory, 10 tabs | 2,173 MB | **1,739 MB** | 1,992 MB |
| Memory, 20 s after closing 10 tabs | **142 MB** | 350 MB | 784 MB |
| CPU (one core), blank | **0.06%** | 0.19% | 0.18% |
| CPU (one core), 10 tabs idle | 24% | **5%** | 14% |
| Speedometer 3.1 (higher is better) | 54–57 | **66–68** | 63–65 |

First contentful paint, median in ms:

| | Frame, Strict | Frame, blocking off | Chrome 158 | Helium 0.22 |
|---|---|---|---|---|
| Guardian | 163 | **91** | 100 | 128 |
| Independent | 337 | 277 | **268** | 280 |
| Daily Mail | 1,535 | **642** | 1,208 | 2,096 |
| CNN | 476 | 217 | 176 | **152** |
| Forbes | 203 | 174 | **92** | 116 |
| Wikipedia | 84 | **81** | 208 | 228 |

Paint times are rough: two or three loads per site, with Frame measured about an hour before the others.
