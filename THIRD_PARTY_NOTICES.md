# Third-party notices

Hestia is Apache-2.0 (see `LICENSE`). It credits the following works.

## slcr/ha-frame-starter

The Frame theme follows the palette, type direction and screen layouts of
ha-frame-starter (<https://github.com/slcr/ha-frame-starter>), rebuilt in
SwiftUI. No code is copied: the Swift code is Hestia's own, and its
illustrations and photos are not used.

```
MIT License

Copyright (c) 2026 Chris Jahn

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## MeteoAlarm

The official weather warnings Hestia shows are read by the iPad from EUMETNET's
MeteoAlarm (<https://www.meteoalarm.org>), where national weather services
publish them; for Serbia that is the Republic Hydrometeorological Service
(RHMZ). They are used under MeteoAlarm's terms
(<https://meteoalarm.org/en/live/page/terms-and-conditions>), equivalent to
CC BY 4.0 with conditions of its own; `docs/adr/0010-warnings-from-meteoalarm.md`
says how they are met. None are included in this repository.

## Fonts

The Paper and Dial themes use system fonts (New York, SF, SF Rounded).

Frame bundles these faces, unmodified, under the SIL Open Font License 1.1.
Each licence ships with the app (`Hestia/Fonts/<family>-OFL.txt`).

| Family | Files | Source, pinned commit | Copyright |
|---|---|---|---|
| Oswald | `Oswald-SemiBold.ttf` | <https://github.com/googlefonts/OswaldFont> `89795261ac9eeb9aa8cd99f43982c4e4b0e53261` | Copyright 2016 The Oswald Project Authors |
| Bitter | `Bitter.ttf` (upstream `Bitter[wght].ttf`, renamed) | <https://github.com/solmatas/BitterPro> `de749c69b5ffdb4b109c10d8fc331c3ecc4e39c5` | Copyright 2011 The Bitter Project Authors (https://github.com/solmatas/BitterPro) |
| Golos Text | `GolosText-{Regular,Medium,SemiBold,Bold}.ttf` | <https://github.com/googlefonts/golos-text> `4675bc94a323a730ffe6d26748e84d4daccca7a0` | Copyright 2019 The Golos Text Project Authors (https://github.com/googlefonts/golos-text) |

SHA-256:

```
ef2b9a711fb02f1e5823b34da1b7450e0fc76793b7d733a8b41006e24916d4a7  Bitter.ttf
801bf2fa45eef3665bee25e602df0484ad6b7146c7652966c9281584867b1271  GolosText-Bold.ttf
7e99682c9af91fca5297dc754b3320705625ad8bccd94735986bbacf7acbe05e  GolosText-Medium.ttf
8e4432515b22cba0d50ed8c4778d2ecd92f849679afc320e2750dd18f0522fbd  GolosText-Regular.ttf
5f97e852a85def72cd4266cc88289cf0e61a141775973321b0a0821f29e13d51  GolosText-SemiBold.ttf
8c5e61737c100d0a1ca87a9a1608afc53246b8a77f8d73c56b03406adc2d9282  Oswald-SemiBold.ttf
```
