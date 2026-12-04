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
- [x] Pages from history suggested as you type in the address bar, sites that start with what you typed first; ↑ ↓ to choose
- [x] Four sections of tabs (Personal, Work, Reading, Side project), ⌘1–⌘4, with a list of a section's tabs on ⇧⌘\
- [x] Drag a tab onto a section's dot to move it there
- [x] Saved tabs for each section, on its start page (⌘D)
- [x] Tabs reopen after quitting, in their windows, sections and splits; each page loads when you go to it. Can be turned off in Settings
- [x] Split view: drag a tab onto the page to show two side by side
- [x] Next and previous tab with ⇧⌘] ⇧⌘[ or ⌃⇥ ⌃⇧⇥
- [x] Full-screen video and page elements
- [x] Web Inspector: right-click a page and choose Inspect Element
- [x] Find in page (⌘F), with every match highlighted and counted
- [x] Downloads, listed from the tab rail (⌥⌘L), into the Downloads folder
- [x] History (⌘Y), by day and searchable, kept for a year; private windows add nothing to it

**Privacy and security**
- [x] Ad and tracker blocking on by default: EasyList and EasyPrivacy, plus Fanboy's Annoyances in Strict
- [x] Filter lists updated daily, and blocking can be turned off for one site
- [x] The toolbar's shield counts the ads and trackers blocked on the page; its tooltip says how many domains they came from
- [x] HTTPS only, with no exceptions, local addresses included
- [x] Private windows (⇧⌘N) that keep nothing once closed
- [x] Clear browsing data and history by time range, or one site's data at a time
- [x] Pop-ups only from a click; a page's run of dialogs can be stopped
- [x] Links that open another app ask first
- [x] Only what the user clicks or opens downloads; a page asks for each file it starts itself, and frames can't download. Downloaded files are checked by Gatekeeper before they open
- [x] Tracking parameters (`utm_*`, `fbclid`, `gclid` and others) taken out of links

**Not yet**
- [ ] Per-site permissions (camera, microphone, location are denied for now)

## Alpha builds

`scripts/make-dmg.sh` builds Frame in Release and puts a disk image in `build/`, named with the version and a build number that goes up with every commit. With a Developer ID Application certificate in the keychain and a notarytool profile named `frame-notary`, the image is signed and notarized as well.

### Opening an alpha build

Open the disk image and drag Frame onto Applications. Until builds are notarized, macOS says it can't check Frame for malicious software the first time it opens. To open it anyway:

1. Open Frame once and click Done.
2. In System Settings → Privacy & Security, scroll down to "Frame was blocked" and click Open Anyway.

Frame needs macOS 15.4 or later.

## Benchmarks

Measured on 2 December 2026: Apple M5, 24 GB, macOS 27.2.1, Frame Release build. Bold is best.

| | Frame | Helium 0.22 |
|---|---|---|
| Launch to window, warm | **0.33 s** | 0.41 s |
| Memory, blank | **106 MB** | 274 MB |
| Memory, 1 tab | **198 MB** | 452 MB |
| Memory, 5 tabs | **963 MB** | 1,102 MB |
| Memory, 10 tabs | 2,070 MB | **1,571 MB** |
| Memory, 20 s after closing 10 tabs | **215 MB** | 532 MB |
| CPU (one core), blank | **0.06%** | 0.39% |
| CPU (one core), 10 tabs idle | **12%** | 15% |
| Speedometer 3.1 (higher is better) | 61–63 | 61–63 |

First contentful paint, median in ms:

| | Frame, Strict | Frame, blocking off | Helium 0.22 |
|---|---|---|---|
| Guardian | **70** | 98 | 156 |
| Independent | 282 | **250** | 272 |
| Daily Mail | **1,324** | 1,572 | 1,596 |
| CNN | 524 | 518 | **160** |
| Wikipedia | 75 | **71** | 168 |

Paint times are rough: three loads per site after a warm-up, with the cache cleared before each, and Frame measured about 20 minutes after Helium. The Daily Mail varied from 0.9 to 3 s. Forbes is left out: most of Frame's loads got a near-empty page, likely the site's bot check.
