# Frame

A small, private web browser for macOS, built on WebKit.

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
