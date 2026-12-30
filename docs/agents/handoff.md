# Handoff: current state

> The durable, committed pointer to where work stands. Agents read this at session
> start and update it at session end. Format: AGENTS.md → Handoff format.

## Screenshots and launching on the wall iPad (2026-12-30)

- Summary: `scripts/device.sh` has `screenshot` and `launch`, and `run` launches
  Hestia after installing, so nobody taps the icon. `install` stops the old copy
  and waits for the new one: the iPad holds an install back while Hestia runs,
  which is why some builds seemed not to install.
- Files changed: `scripts/device.sh`, AGENTS.md, `docs/testing/device-testing.md`.
- Tests run: on the wall iPad, `run` with Hestia open, then `install` and
  `launch` with it closed; failure cases with stand-in tools; `check.sh`.
- Risks: `pymobiledevice3` (GPL 3.0, a tool on the Mac, not in the app) doesn't
  name iPadOS 16 as tested; a later version could drop it. Without it the script
  works as before, with a tap on the icon.
- Next action: review and merge the branch `feat/device-screenshot-launch`.
- Follow-ups: nothing taps or swipes on the wall iPad.
- Docs updated: AGENTS.md, device testing guide and this handoff.

## Test purge (2026-12-30)

- Summary: 20 tests that couldn't fail or repeated others are gone; 39 that
  caught real bugs are tagged `.good`. The picture tests build each screen once
  and the contrast tests read pixels quickly. `check.sh` builds the package
  beside the app. Five flaky tests are fixed.
- Files changed: `HestiaTests`, `HestiaKit/Tests`, `scripts/check.sh`.
  No app code.
- Tests run: the old suite ten times, the new one repeatedly; numbers in the PR.
- Risks: a run still depends on GitHub having a macOS runner. In December 83
  jobs were cancelled after waiting about 15 minutes for one.
- Next action: merge the PR after review and green CI.
- Follow-ups: starting or stopping Living sky's play sometimes redraws the graph
  and the days once more; the cause is unknown (#183). #179 changes some of the same
  tests, so the second of the two to merge will need a rebase.
- Docs updated: AGENTS.md, `docs/testing/good-tests.md`, regression checklist and
  this handoff.

## Themed screensaver (2026-12-30)

- Summary: Ambient animates the full-screen Belgrade panorama using Home's
  weather effects in all three themes. Dial keeps its event ring above the skyline.
  Night, brightness and wake behavior are unchanged. The CI follow-up
  reserves room for the rain unit in Living sky, including Russian inches.
- Files changed: AmbientScreen, ThemedScreens, WeatherOnScreens, PaperScreens,
  DialScreens, Motion, HeaderSceneryTests, ThemeSnapshotTests, LivingSky,
  LivingSkyTests, DayLineTests and SkySignTests.
- Tests run: scripts/check.sh passed before the full-screen change (1002
  package and 561 app tests). After it, all 12 screensaver cases passed
  in English and Russian, along with the app language check. After enabling
  motion, all 11 targeted tests passed, including start and stop checks in
  every theme and the 12 screensaver renders. After review, all 18 renders
  passed with clear-day and moonlit scenes added. Reproduced all 20 CI
  issues with the US region. After the fix, the three affected tests
  passed with both US and Serbian regions.
- Risks: readability at wall distance and sustained power use on iPadOS 16
  were not measured.
- Next action: merge #181 after review and green CI.
- Follow-ups: none planned.
- Docs updated: CONTEXT.md, regression checklist and this handoff.

## App icon (2026-12-30)

- Summary: Hestia has its own icon, a sun clock: a clock face whose twelve hour
  marks are sun rays. The owner chose it from several variants (no fire in a
  house).
- Files changed: `AppIcon.appiconset` (one 1024 px PNG); its source,
  `docs/design/app-icon.svg`.
- Tests run: see the PR. Installed on the wall iPad.
- Risks: none known; no code changed.
- Next action: merge the icon PR.
- Follow-ups: none.
- Docs updated: this file.

## Day line · one time axis (2026-12-26)

- Summary: the owner chose the combined graph for Day line only. The
  temperature curve stays visible alongside precipitation and wind speeds.
  Frame and Paper show the city. Dial keeps its light.
- Files changed: DayLine.swift, LivingSky.swift (shared layout initializer
  only), DayLineTests.swift and ThemeSnapshotTests.swift.
- Tests run: scripts/check.sh passed (1004 package and 563 app tests).
  After review, DayLineTests and ThemeSnapshotTests passed with Russian
  app text (23 tests, including offset forecasts and incomplete rain data).
- Review: local Codex review found offset labels and mixed precipitation
  scales. Both are covered by tests and fixed.
- Risks: the owner confirmed the screen works on the wall iPad running
  iPadOS 16.7.16. No sustained performance measurements were taken.
- Next action: review the combined Day line PR.
- Follow-ups: no changes to the other weather screens or to the warning source.
- Docs updated: CONTEXT.md, regression checklist, weather design note and this file.

## Paper and Dial on Frame's layout

- Summary: at the owner's request Paper and Dial have Frame's Home, rail and
  Calendar views, each in its own colours, type and shapes. `PageLook` (in the
  environment as `pageLook`) gives a shared view its look; there is one view per
  part, not one per theme. Gone from Paper and Dial: the left rail with its
  clock, the Agenda view, the next days on Home, the member buttons along the
  foot. A tap on a member now filters, a long press opens their page. Home
  Assistant's messages stay on Home until Done in every theme. Ambient, Night,
  the House and the weather screens are as they were.
- Files changed: new `PageLook.swift`, `Paper/PaperWash.swift`; the Home,
  Calendar and rail views read the look; deleted `PaperHomeHeader`,
  `PaperCalendar`, `PaperRail`, `DialCalendar`, `DialRail`; HestiaKit
  `Theme.swift` is only the choice now, `CalendarMode.offered` the views.
- Tests run: `scripts/check.sh`; Frame's pictures compared with `main`'s: they
  differ only in the smoothing of round edges. Paper's and Dial's looked at in
  EN and RU.
- Risks: not seen or timed on the wall iPad.
- Next action: the owner looks at Paper and Dial on the wall iPad.
- Follow-ups: HestiaKit code only its tests still use: `DialLayout`'s timeline
  parts, `Agenda.columns` and `shown`, `HomeLayout.trimmed`,
  `SharedInPersonalView.dimmed`.
- Docs updated: `CONTEXT.md`, `docs/setup-guide.md`, `docs/testing/`, this file,
  the vault design note.

## The weather epic (#145) is done

- Summary: every part is merged and closed. The build of 358f552 is on the wall
  iPad and the owner has approved it. The "next action" lines about #145's parts
  further down are done.
- Tests run on 358f552: HestiaKit 1004, the in-app language check, app 561 of 561
  in English; 542 of 561 in Russian, the 19 being those of #132.
- On the wall iPad: Living sky opened and played 24 hours in Frame with no stall,
  a look's pictures in 0.18 to 0.54 s off the main thread, 116 to 120 MB in use.
- Risks: Paper's weather screens, fog and a real warning in force were not seen on
  the iPad. Home Assistant gives hours for 48 h only, so later days have no graph.
- Next action: none for the epic; pick from #166, #167 or #132.
- Follow-ups: #166, #167, #132.
- Docs updated: this file.

## The Belgrade Waterfront, the river and the time pointer (#174)

- Summary: the owner's second feedback on Living sky. The church gave way to the
  Belgrade Waterfront in Frame's and Paper's city, so also on Home. In Living
  sky the city stands higher over a band of river (Paper's is engraved), and the
  chosen time stands in a capsule over the hours, under a line from the mark;
  the line at the top keeps only its word. Dial is as it was.
- Files changed: app `HeaderArt.swift`, `HeaderPalette.swift` (glass),
  `PaperHomeArt.swift` (the city, `water`), `WeatherSprites.swift`,
  `LivingStage.swift`, `LivingSky.swift` (`LivingPointer`, `LivingLayout`),
  `HeaderScenery.swift`, `GlanceScreen.swift` (`clock`); tests; docs.
- Cost in the simulator, a Frame look at full screen: 0.09 s mean (0.12 at
  most), ten looks 84.5 MB at most, Paper 47 MB; #171's were 0.08, 0.12 and 84.
- Tests run: named in the PR; EN and RU pictures looked at.
- Risks: not seen or timed on the wall iPad. Frame's weather on Home begins at
  least 13 pt further right, for the tower; its smallest line shrinks a little sooner.
- Next action: on the wall iPad, look at Home and the regression checklist's
  Living sky steps (33–36) in Frame and Paper; then close #174.
- Follow-ups: none.
- Docs updated: `CONTEXT.md`, `docs/testing/regression-checklist.md`, this file,
  the vault design note.

## Living sky: a graph under the city, no dotted way (#171)

- Summary: the owner's feedback from the wall iPad. No line for the sun's and
  the Moon's way; they rise and set behind the city, with no jump or kink. The
  strip is a graph: temperature line, figures at every third hour, rain and snow
  bars with figures, "No rain or snow" over a dry day, a mark at the chosen time.
  Dial's rain and snow arcs have figures. Day line renders as before (51 pictures
  compared byte for byte).
- Files changed: app `LivingSky.swift`, `DayLine.swift` (the line and gaps are
  shared), `HeaderScenery.swift` (`behindCity`), `Localizable.xcstrings`;
  HestiaKit `LivingSky.swift`, `WeatherTimeline.swift`, `WeatherPeriods.swift`,
  `WeatherRefresh.swift`; tests; docs.
- Cost in the simulator, a Frame look at full screen: 0.08 s (0.12 at most), ten
  looks 84 MB at most, as before. The graph draws once a day in about 0.03 s.
- Tests run: named in the PR; EN and RU pictures looked at.
- Risks: not seen or timed on the wall iPad.
- Next action: on the wall iPad, the regression checklist's Living sky steps;
  then close #171.
- Follow-ups: none.
- Docs updated: `CONTEXT.md`, `docs/testing/regression-checklist.md`, this file,
  the vault design note.

## The weather checked end to end, and its documents (#156)

- Summary: the documents describe the weather that shipped; the owner's steps
  for the wall iPad are one numbered set in the regression checklist. All three
  weather screens were opened, dragged and closed by touch in Paper and Dial in
  the simulator. One fix: Paper's and Dial's rail showed a second clock on Home
  (the rule of #84 was no longer applied to the drawn rail).
- Files changed: `PanelRail.swift`; `ThemedHomeTests`, `DayLineTests` (no
  longer depends on the simulator's saved weather screen); `CONTEXT.md`,
  `docs/setup-guide.md`, `docs/testing/`, this file.
- Tests run: named in the PR.
- Risks: the wall iPad part of #156 is not done here.
- Next action: the coordinator's run on the wall iPad (#156): the checklist's
  "Weather on the wall iPad", then memory after an hour of Home with all effects.
- Follow-ups: #166, #167.
- Docs updated: `CONTEXT.md`, `docs/setup-guide.md`, `docs/testing/`, this file.

## Living sky, the third weather screen (#154)

- Summary: Settings › Weather › Weather screen has Living sky, in all three
  themes: the screen is the sky over the city, the sun or the Moon is the handle
  of the time (in Dial, on a ring of 24 hours), and 24 hours plays the day once.
  A finger across the sky makes a gust.
- Files changed: HestiaKit `LivingSky.swift` (new); app `LivingSky.swift`,
  `LivingStage.swift`, `SkyPush.swift` (new), `HeaderScenery.swift` (`stage`,
  pictures by scale and cut), `HeaderArt.swift` (`Picture`), `HeaderSketch.swift`
  (`skyLines`, `skyGlow`), `WeatherSprites.swift`, `WeatherStrikes.swift`,
  `SkySigns.swift`, `WeatherScreen.swift`, `WeatherModel.swift`; tests, docs.
- Cost in the simulator, a Frame look at full screen: 0.60 s before (0.80 at
  most), 0.09 s now (0.13 at most). The trial's 1.4 s on the wall iPad would
  become about 0.2 s. Ten looks are kept: 43 MB on the sample day, 84 MB for
  the ten that share the least (Paper 46, Dial 24).
- Tests run: named in the PR; EN and RU pictures looked at.
- Risks: this version is not timed on the wall iPad, only the trial was.
- Next action: on the wall iPad, `docs/testing/device-testing.md`, "Living sky";
  then the end-to-end check (#156).
- Follow-ups: #156.
- Docs updated: `CONTEXT.md`, ADR 0009, `docs/testing/`, this file.

## Light and weather behind Dial's Home (#153)

- Summary: Dial's Home has the header scene as light on dark behind its clock
  row: warm by day, blue at night and in rain, Moon and stars, clouds, rain,
  snow, hail, fog, lightning, gusts, leaves and petals. No city, no ground, no
  lying or drifting snow. The sky in words and the gusts (with the windsock)
  stand beside the temperature. The layout under the header is as it was.
- Files changed: app `Dial/DialHomeSky.swift` (new), `Dial/DialScreens.swift`,
  `HeaderScenery.swift` (`isDialHome`), `HeaderSketch.swift` (`homeGlow`),
  `Localizable.xcstrings`; `DialHomeSkyTests` (new); `CONTEXT.md`,
  `docs/testing/`.
- For the Living sky (#154): `HeaderScenery` takes any height and width;
  `DialHomeSky.shown` and `dialHomeParts` are Home's own, not the full screen's.
  A Dial sky higher than the text must keep words readable: on Home rain and
  snow are at half strength (`fallStrength`) and the gusts sit 16 pt lower. The sketch
  stars are repeated sideways, because a 140 pt sky is narrower than the page.
- Cost: pictures at 2× for the heaviest scene 3.7 MB (Frame's 10.2 MB).
- Tests run: named in the PR.
- Risks: not run on the wall iPad.
- Next action: on the wall iPad, half an hour of Home in the Dial theme:
  `docs/testing/device-testing.md`, "Dial's Home sky".

## An engraved weather scene behind Paper's Home (#152)

- Summary: Paper's Home has the weather behind its header: Paper's sky, and
  Belgrade engraved on the hairline, with its own trees, smoke, snow and hail
  ground. The header says the sky in words and shows the gusts with the windsock;
  a tap on the wind or the Moon says more. The header grew by 32 points; the rows
  under it are a little closer, so the same ones fit.
- Files changed: `Paper/PaperHomeArt.swift` and `Paper/PaperHomeHeader.swift`
  (new), `PaperScreens.swift`; small seams in `HeaderScenery.swift`,
  `HeaderArt.swift`, `WeatherSprites.swift` (`SeasonWays.Bank`: a theme's trees,
  chimneys and tree picture), `SkySigns.swift` (the Moon's words go right of a
  Moon on the left), `HeaderSketch.swift` (the engraved lines met their copies in
  a seam); tests, docs.
- For Living sky (#154): `HeaderScenery` draws the city for Paper when
  `showsCity` is on. Paper's city is a strip 84 of 192 design points high and
  1780 wide (`PaperHomeArt.citySize`); a full screen needs a larger `height`, so
  check its memory. `PaperHomeArt.Part.sharp` draws clouds and fog at the
  screen's scale, four times the memory of the weather screens' soft ones. The
  clear paper is `PaperWash`, behind the words themselves.
- Cost: pictures at 2× for the heaviest scene (a night with a few clouds): All
  and Still 8.1 MB, Calm 7.9 MB (Frame 10.2). Moving on a 1024 pt page: up to 14
  trees, 15 curls of smoke, about 20 leaves or petals, two strips of clouds.
- Tests run: named in the PR; pictures of every condition and season, EN and RU,
  looked at.
- Risks: not timed on the wall iPad.
- Next action: on the wall iPad, `docs/testing/device-testing.md`, "Paper's Home".
- Follow-ups: #154.
- Docs updated: `CONTEXT.md`, `docs/testing/`, this file.

## Official warnings from MeteoAlarm (#155)

- Summary: Serbia's official warnings for an area chosen in Settings › Weather,
  read from MeteoAlarm. A sign beside the weather on Home (three themes), a strip,
  day signs and a sheet on Day line and Columns, tinted hours on Day line's graph.
  Nothing is read until an area is chosen.
- Files changed: HestiaKit `WeatherWarning.swift`, `MeteoAlarm.swift` (new),
  `WeatherRefresh.swift` (`backingOff`); app `WarningsModel.swift`,
  `MeteoAlarmFetch.swift`, `WarningViews.swift` (new), `WeatherModel.swift`,
  `WeatherWiring.swift`, `RootView.swift`, `WeatherScreen.swift`, `DayLine.swift`,
  `WeatherColumns.swift`, `GlanceScreen.swift`, `HomeParts.swift`,
  `PaperScreens.swift`, `DialScreens.swift`, `WeatherSettingsPage.swift`,
  `Localizable.xcstrings`; tests, docs.
- For a new weather screen (#154): place `WarningStrip` and, on days,
  `WarningSign` with `WarningDays.levels`. `WeatherScreenContent` holds the
  sheet; pass its `showsWarnings` on.
- Tests run: `swift test`, the app suites named in the PR; EN and RU pictures
  looked at.
- Risks: not run on the wall iPad. The feed was empty for Serbia on 2026-12-25,
  so real warnings the parser has read are Croatia's, checked by hand. 20
  minutes against MeteoAlarm's 5 to 10 for redistributors: ADR 0010.
- Next action: on the wall iPad choose Settings › Weather › Area and read
  `warnings read` in the log; look at Home and the sheet when there is a warning.
- Follow-ups: #156.
- Docs updated: ADR 0010 (new), ADR 0009, `CONTEXT.md`, `docs/testing/`,
  `THIRD_PARTY_NOTICES.md`, this file.

## Trees, smoke, leaves, petals and lying snow, and Effects (#151)

- Summary: Frame's city lives with the season and the wind: trees that lean,
  smoke in the cold, a white bank after snow. Leaves, petals or drifting snow fly
  on Home and on the weather screens of every theme. Settings › Weather ›
  Effects: All (default), Calm, Still; it applies at once and is kept.
- Files changed: HestiaKit `Landscape.swift` (new: `Season`, `Landscape`,
  `Flight`, `WeatherEffects`, past hours), `HeaderScene.swift`,
  `WeatherReport.swift` (`past`), `WeatherTimeline.swift`; app `SeasonArt.swift`
  (new: the pictures), `WeatherSprites.swift` (new: `SpritesView`, the ways, the
  Effects environment, the count of layers), `HeaderScenery.swift`,
  `HeaderArt.swift`, `HeaderPalette.swift` (`snow`), `WeatherModel.swift`,
  `WeatherSettingsPage.swift`, `RootView.swift`, `StallWatch.swift` (thermal
  state), `WindsockView.swift`, `Localizable.xcstrings`; tests, docs.
- For Paper's and Dial's Home (#152, #153): `scene.landscape` holds every
  decision (`lean`, `sway`, `smoke`, `smokeTilt`, `snowLies`, `flight`). What
  flies is drawn for all three themes already. Trees and smoke take their places
  from `SeasonWays.trees`, `chimneys` and `foot`, which are Frame's, and their
  colours from Frame's palette: Paper needs its own of both. Trees and smoke
  lean by a sign, not by mirroring, because they stand in fixed places. A new
  kind of moving layer belongs in `HeaderScene.movers`, which the log reads.
- Cost: pictures at 2× for the heaviest scene: All and Still 10.2 MB, Calm
  9.9 MB; about 0.3 MB is new. Moving layers on a 1024 pt header: up to 13
  trees, 15 puffs of smoke, 16 leaves or petals, or one strip of drifting snow.
  If All costs too much, drop in this order: the smoke (three animations a
  puff), then the leaves behind the words, then the trees' sway (they can lean
  and stand).
- Tests run: named in the PR; pictures of every season looked at, EN and RU.
- Risks: not timed on the wall iPad. The wind and snow thresholds are guesses to
  tune, all in `Landscape`.
- Next action: on the wall iPad, 30 minutes each of All, Calm and Still:
  `docs/testing/device-testing.md`, "Landscape and Effects".
- Follow-ups: #152, #153.
- Docs updated: `CONTEXT.md`, ADR 0009, `docs/testing/`, this file.

## Lightning, hail, sleet and drifting fog (#150)

- Summary: every weather condition has its own scene on Frame's Home and on the
  Day line in all three themes: a bolt with one soft flash, hailstones that
  bounce, rain and snow together, and fog banks.
- Files changed: HestiaKit `HeaderScene.swift` (`lightning`, `hail`,
  `Fall.sleet`); app `WeatherStrikes.swift` (new: `StrikeView`, `HailView`),
  `HeaderScenery.swift`, `HeaderArt.swift`, `HeaderSketch.swift`,
  `GlanceScreen.swift` (the Moon's room also holds the bolt); tests, docs.
- For the next layers (#151 to #153): `\.headerStrikes` set to false takes
  away the bolt and the flash (for the Calm setting). The bolt's place is
  `Lightning.left`, the hail's ground `Theme.hailGround`; Paper's and Dial's
  Home must give both their own values if their headers differ.
- Tests run: `swift test`, `scripts/l10n-app-language.sh`, the app suites named
  in the PR; pictures of every condition and the live app (RU) looked at.
- Risks: not timed on the wall iPad. Hail is up to about 60 small layers.
- Next action: on the wall iPad, in a thunderstorm, hail or fog (or with sample
  weather), compare `stall`, `frames late` and memory on `today` with before,
  and read `header drew` and `header …, lightning, moving`.
- Follow-ups: #151 to #153.
- Docs updated: `CONTEXT.md`, `docs/testing/`, this file.

## Columns, and the choice of weather screen (#148)

- Summary: a second weather screen in the three themes, chosen in Settings ›
  Weather › Weather screen (first row; Day line stays the default). Days as
  columns on one temperature scale; the open day by its parts with what to wear,
  a part by its hours. Settings saved before it keep their source, entity and
  city; an unknown value costs only itself.
- Files changed: `WeatherColumns.swift` (new); `WeatherPeriods.swift` (a day's
  parts, now from `WeatherTimeline`), `WeatherNote.swift` (the rules over a part),
  `WeatherModel.swift` (`WeatherScreenStyle`), `WeatherScreen.swift`,
  `WeatherSettingsPage.swift`, `HeaderScenery.swift` (`isOnCard`),
  `WeatherLook.swift` (`bar`), `SkySigns.swift` (`isWindBelow`), `AppleWeather.swift` (six more hours, for the last
  night), `Localizable.xcstrings`; tests, docs.
- Tests run: the suites named in the PR; EN and RU pictures looked at.
- Risks: not timed on the wall iPad.
- Next action: on the wall iPad choose Columns, tap every day twice and a few
  parts, and read `frames late` and `header drew` on `weather`.
- Follow-ups: #155 (warnings): a strip between the open day's sky and its parts
  and a sign under a column's symbol have their place marked in
  `WeatherColumns.swift`. #154 (Living sky): a case of `WeatherScreenStyle`.
- Docs updated: `CONTEXT.md`, ADR 0009, `docs/testing/`,
  `docs/weather-advice.md`, this file.

## The Moon, the wind's direction and a windsock (#149)

- Summary: the sky of Frame's Home and of every theme's Weather screen has the Moon in its phase while it is up at the weather's
  place; clouds, rain, snow and gusts go where the wind goes; a windsock stands by
  the gusts on Home (which had no wind figure before) and the Weather screen.
  Taps on the Moon and the sock say what they show.
- Files changed: HestiaKit `MoonPhase.swift` (`MoonPosition`), `Windsock.swift`
  (new), `WeatherReport.swift` (`direction`, `location`), `HAWeather.swift`,
  `HeaderScene.swift`, `WeatherTimeline.swift`; app `WindsockView.swift`,
  `SkySigns.swift` (new), `HeaderScenery.swift`, `HeaderArt.swift`,
  `HeaderSketch.swift`, `HomeParts.swift`, `GlanceScreen.swift`, `DayLine.swift`, `AppleWeather.swift`,
  `WeatherModel.swift`, `DebugOptions.swift`, `Localizable.xcstrings`; tests.
- For the next layers (#150 to #153): `HeaderScene` decides, `HeaderScenery` draws.
  A `stream` mirrors itself for a westerly, so draw every tile going right. Take
  the header's width from `pictures(_:width:)`: a `GeometryReader` inside that
  stack is as wide as the clouds' strips. `WindsockView`
  takes its colours; Paper's and Dial's Moon is in `HeaderSketch.swift`.
- Home Assistant is asked for `/api/config` with each weather refresh, for its
  home's place; the kept report holds it in whole degrees only.
- Tests run: `swift test`, the app suites named in the PR, RU and EN pictures.
- Risks: not timed on the wall iPad.
- Next action: on the wall iPad compare `stall`, `frames late` and memory on
  `today` and `weather` with before, and read `windsock drew in`.
- Follow-ups: #150 to #153. #148 (above) shows the sock and the Moon in Columns.
- Docs updated: `CONTEXT.md`, `docs/testing/`, this file.

## Day line in Paper and Dial, the #54 overlay gone (#147)

- Summary: Day line has Paper's and Dial's own looks, with the same content and
  gestures as Frame's. The #54 overlay, its views and its strings are
  removed. Frame's pictures are pixel-identical.
- Files changed: `WeatherLook.swift` (new: colours, type, symbols and shapes of
  a theme's weather screens, read from `\.weatherLook`; #148 uses it),
  `HeaderSketch.swift` (new: the two skies); `DayLine.swift`,
  `WeatherScreen.swift`, `HeaderScenery.swift`, `HeaderArt.swift`,
  `WeatherParts.swift` (symbol tones), `Localizable.xcstrings`; tests, docs.
  `WeatherWindow.swift` deleted.
- Speed: the new skies are drawn, kept, moved and freed like Frame's.
- Tests run: `swift test`, `scripts/l10n-app-language.sh`, the app suites
  named in the PR; EN and RU pictures looked at.
- Risks: not timed on the wall iPad.
- Next action: on the wall iPad, in Paper and in Dial, open the weather, drag
  along the line and read `header drew` and `frames late` on `weather`.
- Follow-ups: #148 (Columns, with `WeatherLook`), done above. `HourlyStrip` and `DayBarRow` in `WeatherParts.swift` were already unused.
- Docs updated: `CONTEXT.md`, `docs/testing/`, `docs/weather-advice.md`, this
  file.

## Day line, Frame's Weather screen (#146)

- Summary: the first of three weather screens (epic #145). A tap on Frame's
  weather opens a day as a line to drag along, under a sky that shows the
  chosen instant, with the six days as cards. Paper and Dial keep the old
  overlay until #147. Apple Weather is asked for six days of hours.
- Files changed: `WeatherTimeline.swift` (HestiaKit), `WeatherScreen.swift`,
  `DayLine.swift` (new); `HeaderScenery.swift`, `HeaderScene.swift`,
  `HomeForecastTrack.swift`, `WeatherRefresh.swift`, `AppleWeather.swift`,
  `RootView.swift`, `DebugOptions.swift`, `Localizable.xcstrings`; tests.
- Speed: a drag redraws the handle, and every ten minutes of forecast the
  reading; never the line (a test counts). Skies are drawn once off the main
  thread, ten kept at most (about 25 MB), and freed with the screen.
- Tests run: `swift test`, all the app's tests, RU and EN pictures.
- Risks: not timed on the wall iPad yet; the simulator says nothing about its
  speed.
- Next action: install on the wall iPad, drag, read `frames late` on `weather`.
- Follow-ups: #147 (Paper and Dial), then the rest of #145.
- Docs updated: `CONTEXT.md`, ADR 0005, `docs/testing/`, this file.

## In use at night is dim (#140)

- Summary: at night an unlocked panel has its own brightness (15% by default,
  never above the day level when first added), with a slider in Settings ›
  Screen. Before, a touch at night lit the screen at 80% for the lock timeout.
- Files changed: `DisplayBrightness.swift` (`BrightnessLevel`),
  `DisplayStateMachine.swift` and `DisplayModel.swift` (`isNight`),
  `PanelSettingsModel.swift`, `RootView.swift`, `ScreenSettingsPage.swift`,
  `Localizable.xcstrings`; tests; `CONTEXT.md`.
- Tests run: `./scripts/check.sh`.
- Wall iPad (2026-12-25, from its log): woke at 0.15 on a person seen, stayed
  there on touch, and kept the 5% the owner then chose.
- Risks: none known.
- Next action: #143, the in-use level from the room's light.
- Follow-ups: after an install Hestia stays closed, and the screen at iPadOS's
  own brightness, until someone taps its icon.
- Docs updated: `CONTEXT.md` (Settings), this file.

## School holidays, and the timetable on a member's page

- Summary: the owner couldn't find where to edit the school timetable and missed
  the holidays. The wall log shows Family and a member's page opened, never the
  timetable's. A member's page now has a School Timetable row (an exception in
  ADR 0009). A timetable has **holidays**: a third choice beside the shifts, with
  a name, a first and a last day. No lessons show then, Home and the school week
  name the holiday, and the next school day is the first after it.
- Subject icons (owner's wish, same branch): `SchoolSubject` finds one from the
  subject's name (Russian, Serbian, English), for the agenda, the person page,
  the school week and the editor's row. No setting; an unknown name has the book.
- Files changed: `HestiaKit/…/Family/SchoolTimetable.swift`,
  `SchoolSubject.swift` (new), `SchoolAgenda.swift`; `Hestia/Screens/SchoolHome.swift`,
  `SchoolText.swift`, `HomeParts.swift`, `FamilyViews.swift`,
  `Settings/SchoolTimetableEditor.swift`, `Settings/FamilySettingsPage.swift`,
  `Localizable.xcstrings`; tests; `CONTEXT.md`, ADR 0009.
- Tests run: `swift test`, the app's tests, RU pictures of the changed pages. By
  hand in the simulator: a new member, their timetable from their page, a subject
  and an end time changed, a lesson removed, holidays added, a restart.
- Risks: not seen or timed on the wall iPad. An older Hestia drops the holidays
  on its next settings save. Shifts alternate through holidays by the calendar.
- Next action: review, merge, install on the wall iPad.
- Follow-ups: none.
- Docs updated: `CONTEXT.md`, ADR 0009, this file.

## No weather source on the screens

- Summary: Ambient, Home (all themes) and the weather screen no longer name the
  weather's source; its credit and Apple's legal link are in Settings › Weather.
- Files changed: `Hestia/Screens/WeatherParts.swift`, `HomeParts.swift`,
  `WeatherWindow.swift`, `WeatherOnScreens.swift`, `Paper/PaperScreens.swift`,
  `Dial/DialScreens.swift`, `Settings/WeatherSettingsPage.swift`.
- Tests run: `./scripts/check.sh`; snapshots of the changed screens.
- Risks: WeatherKit's terms ask for the credit wherever its data shows (ADR 0005).
- Next action: install on the wall iPad.
- Follow-ups: none.
- Docs updated: ADR 0005, this file.

## Frame Home end to end (#118)

- Summary: a made-up household (`FakeHousehold`) drives Frame's Home and rail
  over the real models on fixed dates (`HouseholdTests`); `GlanceScreen` takes
  a `fixedNow` for it. After the first wall-iPad results: the header's Moon and
  its window are gone (the phase stays on the forecast's night hours); the
  scale's lanes have no dashed lines (a lane not known whole has no track); a
  day crossed draws only the day coming in (each day is its own hosted view),
  and the agenda keeps its scroll view across days.
- Wall-iPad figures (same scripted gesture, 8 days out and back at a day each
  half second, two runs each): a typical day crossing 0.31–0.32 s before the
  day-by-day strip and 0.17–0.18 s after; longest 0.34–0.35 s and 0.19–0.20 s.
  The agenda change came later and is measured only in the simulator (a
  crossing 28–36 ms before, 19–27 ms after).
- Files changed: `Hestia/Screens/HomeScale.swift`, `HomeParts.swift`,
  `GlanceScreen.swift`, `MoonViews.swift`, `ThemedScreens.swift`,
  `WeatherWindow.swift`, `HomeDay.swift`, `PanelRail.swift`, `RootView.swift`,
  `App/DisplayModel.swift`, `Localizable.xcstrings`;
  `HestiaKit/…/Home/HomeForecastTrack.swift` (`slice`); tests; docs.
- Tests run: `./scripts/check.sh`; RU and EN pictures of the household at
  1024 × 768 and 1194 × 834, menu shut and open.
- Risks: `HouseholdTests` draws a Friday in September 2026
  in the simulator's time zone. The owner waived #118's VoiceOver and Reduce
  Motion checks (2026-12-23): not done, not passed.
- Lag, step 14 (2026-12-23): the owner said better but still there, and chose
  to hold the list and cards until the scale stops (#133, `a149902`; fixes
  after review follow it). Measured on the wall iPad, two runs each, before →
  after: typical day crossing 0.16 → 0.07 s; late time over a gesture 6.8–6.9 →
  1.34–1.35 s; longest frame 0.19–0.21 → 0.14 s; the one update at the stop
  0.07 → 0.14 s (longest 0.18 s).
- The held list was still jerky (owner). Now a week each side is drawn while
  the scale rests (`ScaleWindow`). Wall iPad, before → after: worst frame of a
  crossing, median, 63–68 → 20–26 ms; crossing frames over 33 ms 16 → 3–6 of
  32; memory 97–99 → 113–115 MB. Later changes to the window's edge are not
  re-measured there. Camera and clouds made no difference.
- Frame's Home lists only the day in the date row (owner, 2026-12-24). Today
  tap in the simulator: 36 → 12 ms median.
- Merged with `main` (#137, #138). `Held` keeps what `RootView` changes from
  Home under Settings, and Home draws it when Settings close
  (`HomeScaleTests`). Home's own models and minute tick still redraw it under
  Settings, and the days ahead are then built again, one to a turn (of
  interest to the #134 stalls).
- Wall iPad, 2026-12-24 (build of `a5fd9ac`): the owner crossed several days,
  Tomorrow included, and tapped Today: "everything is smooth". The log has no
  stall or late-frames line in that check (the Today tap had stalled
  0.38–0.50 s); first frame 0.39 s, calendar loads 0.9–1.9 s. Camera and lock
  were confirmed with #135.
- Next action: done; merged in PR #133. Epic #104's own criteria are the
  orchestrating thread's.
- Follow-ups: #132 (older text tests fail in Russian).
- Docs updated: `CONTEXT.md` (Home, Moon, lanes), regression checklist, this
  file.

## Settings smooth on the wall iPad (#134)

- Summary: a Settings page is built a part a frame (`SettingsForm(steps:)`), the
  areas show before the first page, and Home under Settings is drawn once after
  they opened and once after they closed, never in the same frame. The time went
  into iPadOS laying out its own controls, 0.02–0.05 s each, not into our code.
- Files changed: `Hestia/Screens/Settings/` (`SettingsParts.swift` and the
  pages), `RootView.swift` (`Held`, `panelIsCovered`); `SettingsScreenTests`,
  `LanguageTests`; ADR 0009.
- Tests run: the parts of `./scripts/check.sh`; EN snapshots of every page.
- Wall iPad, 2026-12-24, scripted run: no stall. Figures before and after are in
  ADR 0009 (Consequences). The script was a temporary build and is not in the
  repo.
- Risks: a page's lower rows come a moment later than its first. A countdown's
  page has one frame 0.24 s late, just under a stall.
- Next action: done once merged.
- Follow-ups: none.
- Docs updated: ADR 0009, this file.

## Settings redesigned (#134, ADR 0009)

- Summary: Settings are two native columns: six areas, one page at a time, at
  most one page over it. Only the chosen page is built, each page observes only
  its own models, and the panel underneath is held while Settings cover it. A
  keypad replaces the keyboard for the PIN. Calendars, their owners and colours
  are one list. Gone: the to-do browser, the messages how-to (now in the setup
  guide), symbol pictures, the separate Glance brightness.
- Files changed: `Hestia/Screens/Settings/` (new folder, replaces the section
  files), `Screens/SchoolText.swift`, `PresenceOverlay.swift`, `RootView.swift`
  (`Held`, `SettingsContext`); `HestiaKit/…/Family.swift`
  (`CalendarAssignment`), `DisplayBrightness.swift`, `Countdown.swift`
  (`byDate`); `Localizable.xcstrings`; tests.
- Tests run: `./scripts/check.sh`; EN and RU snapshots of every page.
- Wall iPad, 2026-12-24: the owner used it and found it good. The stalls seen
  then are fixed in the section above.
- Risks: none known.
- Next action: done; merged in PR #138.
- Follow-ups: none. #70 (Paper and Dial Settings) is closed; ADR 0009 replaces
  it.
- Docs updated: ADR 0009, `CONTEXT.md`, setup guide, device testing, `AGENTS.md`.

## Camera only on the screensaver (#135)

- Summary: the camera looks only in Ambient (and Night with Also at night).
  Unlocked (Glance, Active) ends a set time, 15 minutes by default, after
  unlocking or the last touch, straight to the screensaver. One setting
  replaces the Active and Glance timeouts; older panels get the default. The
  HA presence sensor is on while unlocked, off with presence off. The sensor
  feed no longer drops the second of two changes made at once.
- Files changed: `HestiaKit/…/DisplayState`, `Presence`,
  `Settings/PanelSettings.swift`; `App/DisplayModel.swift`,
  `PresenceModel.swift`, `PanelFeed.swift`, `PanelSettingsModel.swift`;
  `Screens/PanelSettingsSections.swift`; `Localizable.xcstrings`; tests; docs.
- Tests run: `./scripts/check.sh`.
- Wall iPad, 2026-12-24: tried by the owner. The log shows the lock 30 s after
  the last touch, the camera looking only then, and a person waking it.
- Risks: someone still there when the time runs out sees the screensaver
  briefly (accepted on the issue).
- Next action: done; merged in PR #137.
- Follow-ups: none.
- Docs updated: `CONTEXT.md`, regression checklist, this file.

## Household lanes on the time scale (#113)

- Summary: under Everyone, Frame Home's scale has a named lane per family
  member and one for the household (shared-only and unassigned calendars), on
  the forecast's axis. A picked person, or a household without members, keeps
  one lane. School is a faint first-bell-to-last bar under the lessons, in
  personal views too. Each lane is dashed and marked on its own coverage.
- Files changed: `HestiaKit/…/Home/HomeTimeline.swift` (`Lane`, `LaneOwner`,
  taps by lane; `Day.isConfirmed` moved to `Lane.coverage`),
  `Hestia/Screens/HomeLanes.swift` (new), `HomeScale.swift`,
  `GlanceScreen.swift`, `CoverageNotice.swift` (`CoverageLine.symbol`),
  `App/CalendarModel.swift` (`householdCoverage`), `Localizable.xcstrings`;
  tests `HomeLaneTests` (new), `HomeTimelineTests`, `HomeScaleTests`,
  `HomePageTests`, `ThemeSnapshotTests` (`*-lanes-*`).
- Tests run: `./scripts/check.sh`; EN and RU snapshots with made-up people.
- Risks: not seen on the wall iPad (iPadOS 16, A9): whether 14 pt lanes and
  their names read from across the room, hitting a thin bar, how the taller
  strip drags. A lane has no mark for an all-day plan; it stays
  in the agenda.
- Next action: #118 (the wall-iPad check; what to check is in the PRs).
- Follow-ups: none.
- Docs updated: `CONTEXT.md` (Time scale, Lanes), this file.

## Silver lunar phases (#117)

- Summary: Frame Home shows now's lunar phase under the header's temperature,
  opening a window with the next four principal phases; each night hour of the
  forecast has the phase of its own date. `MoonPhase` (HestiaKit) computes it
  from the instant. Forecast hours whose source says nothing about daylight now
  take it from the report's sunrise and sunset.
- Files changed: `HestiaKit/…/Weather/MoonPhase.swift` (new),
  `Home/HomeForecastTrack.swift`, `Weather/HeaderScene.swift` (`SunTimes`);
  `Hestia/Screens/MoonViews.swift` (new), `WeatherParts.swift`
  (`ForecastSymbol(date:)`), `GlanceScreen.swift`, `HomeParts.swift`,
  `HomeDay.swift`, `PanelRail.swift`, `App/DisplayModel.swift`
  (`PanelScreen.moon`), `RootView.swift`, `Localizable.xcstrings`; tests
  `MoonPhaseTests`, `MoonTests` (new), `HomeForecastTrackTests`,
  `DisplayWiringTests`, `RailTests`, `ThemeSnapshotTests` (`rail-frame-moon`).
- Tests run: `./scripts/check.sh`; EN and RU snapshots with made-up reports.
- Risks: not seen on the wall iPad: the disc's size from across the room, and
  the night icons at 16 pt. The weather screen keeps the system's crescent for
  its night hours.
- Next action: #118; the owner's wall-iPad steps are in the PR.
- Follow-ups: none.
- Docs updated: `CONTEXT.md` (Moon, Header scene), this file.

## The forecast on the time scale (#116)

- Summary: Frame Home's forecast is drawn on the scale's own `TimeAxis`: hour,
  symbol, temperature, a warm trace and blue shading over wet hours, with "No
  forecast" where nothing is covered. With the scale put away the day shown has
  its own compact strip. A tap on the forecast opens the weather screen. The
  scale's own hour names moved to the odd hours, clear of midnight.
- Files changed: `HestiaKit/…/Home/HomeForecastTrack.swift` (new),
  `HomeTimeline.swift`, `HomeLayout.swift` (the old column maker removed);
  `Hestia/Screens/HomeScale.swift`, `HomeParts.swift`, `GlanceScreen.swift`,
  `WeatherParts.swift` (`ForecastSymbol`), `Localizable.xcstrings`; tests
  `HomeForecastTrackTests` (new), `HomeScaleTests`, `ThemeSnapshotTests`
  (`*-forecast-*`).
- Tests run: `./scripts/check.sh`; EN and RU snapshots with made-up reports.
- Risks: not seen on the wall iPad (iPadOS 16, A9): the palette-coloured
  symbols and how smoothly the taller strip drags. A partly cloudy night from
  Home Assistant shows a sun when the source doesn't say it is night.
- For #113: more lanes go under `ScaleStrip.Layout.lane`, which `height`
  follows. For #117: `ForecastSymbol` is the one view to a named hour (in
  `ScaleStrip.symbols` and the compact strip); give the night ones the moon.
- Next action: #113, then #117; the owner's wall-iPad steps are in the PR.
- Follow-ups: none.
- Docs updated: `CONTEXT.md` (Home, Forecast on Home), this file.

## Home's time scale (#112)

- Summary: Frame's Home has a strip under the date row that slides under a red
  cursor, seven days and more either way. The date, lessons, next school day
  and agenda follow it; taps on bars and agenda rows choose an event. The rail's
  ruler hides it (`DisplayModel.toggleScale`, kept in `home.timeScale`).
  `ReadingContext` holds the instant (`moment`) and the row (`selected`).
  During a drag only the cursor and the agenda watch the finger (`HomeScrub`);
  the page reads one instant a day crossed and one at the end, and
  `CalendarModel.browse` asks at most once a week of dragging.
- Files changed: `HestiaKit/…/Home/HomeTimeline.swift` (new: `TimeAxis`,
  `HomeTimeline`, `HomeFocus`), `ReadingContext.swift`, `WeekLayout.swift`;
  `Hestia/Screens/HomeScale.swift` (new), `GlanceScreen.swift`,
  `HomeParts.swift`, `PanelRail.swift`, `ThemedScreens.swift`, `RootView.swift`,
  `App/DisplayModel.swift`, `App/CalendarModel.swift`, `Localizable.xcstrings`;
  tests `HomeTimelineTests`, `HomeScaleTests` (new), `CalendarModelTests`,
  `HomeDayTests`, `HomePageTests`, `ThemeSnapshotTests` (`frame-scale-*`).
- Tests run: `./scripts/check.sh`; EN and RU snapshots; in the iPadOS 27
  simulator with made-up plans: drags and flings through midnight both ways, a
  touch that stops a glide, taps on a bar and a row, the edge swipe over the
  strip, the ruler, Today, and the first touch on Glance.
- Risks: not seen on the wall iPad (iPadOS 16, A9): how smoothly it drags.
  Snapshots draw the strip without its scroll view
  (`ImageRenderer` draws no UIKit), so look at the running app after changing
  `ScaleScrollView`: one picture wider than 8192 pixels stayed blank there
  only, hence `ScaleStrip.tile`.
- For #113, #116 and #117: draw on the same axis. `HomeScale` makes the
  `TimeAxis`; `ScaleStrip` draws in its points, so lanes, forecast hours and
  the moon belong there (more `draw…(in:)`), and `HomeScale.height` grows. The
  strip is above the forecast because the forecast is on today only and the
  strip must not move during a drag; #116 merges the two.
- Next action: #113, then #116 and #117; the owner's wall-iPad steps are in the
  PR.
- Follow-ups: none.
- Docs updated: `CONTEXT.md` (Time scale, Reading context, Rail, Home), device
  testing, this file.

## The week's chores on Frame's Home (#110)

- Summary: a picked child's card on Home is **Chores this week**: "1/3" in
  place of the bar, the offline or error line above the rows, rows of 44 pt, so
  three show whole above the next school day at 1024 × 768 (before, the third
  was cut off). Another week says "Current week" (`CountdownDay.isSameWeek`).
  The card is a new view per member (`.id`), so a switch drops the earlier
  list at once and no longer celebrates the next child's finished list.
  The person page is unchanged.
- Files changed: `HestiaKit/…/Family/SchoolTimetable.swift`,
  `Hestia/Screens/FamilyViews.swift`, `GlanceScreen.swift`,
  `Localizable.xcstrings`; tests `HomeChoresTests` (new), `ReadingContextTests`,
  `ToDoModelTests`, `ThemeSnapshotTests` (`*-chores-*`).
- Tests run: `./scripts/check.sh`; RU and EN snapshots at 1024 × 768 with
  synthetic data.
- Risks: not seen on the wall iPad (iPadOS 16). With stars and a message both,
  the third chore needs a short scroll. A picked child's chores still take the
  Countdown's place (as before); Everyone shows it.
- Next action: the rest of #104.
- Follow-ups: #118's wall-iPad checks cover this card.
- Docs updated: `CONTEXT.md` (Home), `docs/chores.md`, this file.

## Lessons in the agenda, the next school day and the school week (#109)

- Summary: Frame's Home and person page list a student's lessons among their
  appointments. `Family.lessons(on:for:)` makes them, dated, from the
  timetable; `HomeLayout.days` puts them with the events for Home (one by one
  on the day shown, one School row a day after it) and `PersonAgenda.days` for
  the person page. They are `CalendarEvent`s with a `SchoolMark`, made on the
  way to the screen, so no calendar, kept file or HA call has them.
  `Family.schoolCoverage` joins the calendars' coverage. `HomeSchool` holds the
  day's shift and times, each student's next school day (a card on the side; a
  tap opens it, on Glance too) and the school week (a table in place of the
  day), which the rail's action opens (`DisplayModel.toggleSchoolWeek`).
- Files changed: `HestiaKit/…/Family/SchoolAgenda.swift` (new),
  `SchoolTimetable.swift`, `Family.swift`, `ReadingContext.swift`,
  `CalendarEvent.swift`, `Theme.swift`; `Hestia/Screens/SchoolHome.swift` (new),
  `GlanceScreen.swift`, `HomeParts.swift`, `HomeDay.swift`, `FamilyViews.swift`,
  `SchoolSettings.swift` (`SchoolText` shared), `PanelRail.swift`,
  `RootView.swift`, `DisplayModel.swift`, `Localizable.xcstrings`; tests
  `SchoolAgendaTests`, `SchoolHomeTests`, `AccessibilityTree` (new),
  `ReadingContextTests`, `ThemeSnapshotTests` (`*-school-*`).
- Tests run: `./scripts/check.sh`; RU and EN snapshots at 1024 × 768 and
  1194 × 834 with a made-up school on fixed dates.
- Risks: not seen on the wall iPad (iPadOS 16). School holidays aren't known,
  so lessons show through them until the timetable is turned off.
- Next action: #112 and #113 can take a student's day from `Family.lessons` and
  its first-to-last span from `Family.schoolDays`.
- Follow-ups: the Calendar screen shows no lessons.
- Docs updated: `CONTEXT.md` (Lesson, Next school day, School week, Home), this
  file.

## Frame's rail on the right, hidden until asked (#106)

- Summary: Frame's Active has the whole width. A menu button at the bottom
  right (on Glance too) or a swipe in from the right 16 pt opens an icon-only
  rail on the right, about 6 % wide; › or an outward swipe shuts it. It is shut
  whenever Active starts, stays open across screens, and opening it keeps the
  screen, person, day and scroll. Paper's and Dial's left rail is unchanged.
  Frame's rail lost its small clock, so Calendar and House show no time.
- Files changed: `HestiaKit/…/Home/Rail.swift` (new: `RailMetrics`,
  `RailSwipe`); `Hestia/Platform/RailSwipeObserver.swift` (new);
  `Hestia/Screens/PanelRail.swift` (rail, menu button, `RailLayout`),
  `GlanceScreen.swift`, `HomeDay.swift` (`GlanceTarget.menu`), `FamilyViews.swift`,
  `HomeMessages.swift`, `CountdownCard.swift`, `HouseViews.swift`,
  `RootView.swift`, `App/DisplayModel.swift`, `Localizable.xcstrings`; tests.
- Tests run: `./scripts/check.sh`; snapshots at 1024 × 768 with the rail shut
  and open; in the iPadOS 27 simulator, the edge swipe, the outward swipe (one
  starting on SETUP opens nothing), a vertical drag at the edge, a pan inside
  the page and Settings' PIN from the rail.
- Risks: not seen on the wall iPad (iPadOS 16): the edge swipe.
- For the time scale: give `PanelRail(actions:)` a `RailAction` only
  while there is something to show. A card that can sit at the bottom right
  reads `\.cardFoot` (Home sets it on its last side card).
- Next action: the rest of #104.
- Follow-ups: #118's wall-iPad checks cover the rail.
- Docs updated: `CONTEXT.md` (Rail, Screen), device testing, this file.

## One person, one day at a time in Frame (#107)

- Summary: Frame's Home has Everyone and up to eight names on its top right and
  a date row with ‹ ›, one heading ("Tomorrow, Wednesday, December 23") and
  Now / ↩ Today. `ReadingContext` (HestiaKit) holds the person and the day;
  `DisplayModel.reading` keeps it for Home and Calendar and drops both when
  Active ends, also when no tick saw it end (`send` now applies the time
  first). Home lists a browsed day alone, from the rows of that day only, and
  loads it with its neighbours through `CalendarModel.browse`. In Frame a
  person's view, their page included, holds only their own calendars
  (`Theme.sharedInPersonalView`); Paper and Dial are unchanged. On Glance the
  waking touch also takes a name, a day arrow or a Done (`GlanceTarget`).
- Files changed: `HestiaKit/…/Home/ReadingContext.swift` (new), `Family.swift`,
  `HomeLayout.swift`, `Theme.swift`; `Hestia/Screens/HomeDay.swift` (new),
  `GlanceScreen.swift`, `HomeParts.swift`, `FamilyHome.swift` (`HomePeople`),
  `CalendarScreen.swift`, `FamilyViews.swift`, `RootView.swift`,
  `DisplayModel.swift`, `Localizable.xcstrings`; tests.
- Tests run: `./scripts/check.sh`; RU and EN snapshots at 1024 × 768 and
  1194 × 834 with synthetic data.
- Risks: not seen on the wall iPad (iPadOS 16).
- Next action: #106 (the rail) can route its touches through `GlanceTarget`;
  #109 and #112 read the day from `model.reading`.
- Follow-ups: the hours strip shows on today only until #116 gives another day
  its own.
- Docs updated: `CONTEXT.md` (Reading context, Home), this file.

## Belgrade in Frame's header (#115)

- Summary: Frame Home's header is an original drawing of Belgrade in the
  weather and the light of now: a church (the Belgrade Waterfront since #174), the Ada Bridge, the fortress with
  Pobednik, the river; clouds by cover and wind, gusts, rain, snow, fog, stars
  and lamps with their reflections. `HeaderScene` (HestiaKit) decides what it
  shows; `HeaderArt` draws each picture once per look, off the main thread;
  `HeaderScenery` layers them and Core Animation moves them. The header went
  from 21 to 25 % of the screen so that the city stays under the text, and the
  members have a light card behind them. Home Assistant's `sun.sun` is read with
  the weather for the sunrise and sunset (optional: one more GET per refresh).
- Files changed: `HestiaKit/…/Weather/HeaderScene.swift` (new),
  `WeatherReport.swift` (`WeatherSun`), `HAWeather.swift`, `HomeLayout.swift`;
  `Hestia/Screens/HeaderArt.swift`, `HeaderPalette.swift`, `HeaderScenery.swift`
  (new), `GlanceScreen.swift`, `HomeParts.swift`, `Frame.swift`, `Motion.swift`,
  `RootView.swift`; tests `HeaderSceneTests`, `HeaderSceneryTests` (new),
  `HAWeatherTests`, `ThemeSnapshotTests` (`frame-header-*`).
- Tests run: `./scripts/check.sh`; RU and EN snapshots at 1024 × 768 and
  1194 × 834; contrast measured over every light and weather; the moving header
  compared with a still one (numbers in the PR).
- Risks: speed, memory and colours on the wall iPad are unchecked (A9, 2 GB).
  Its log says `header …`, `header drew …` and `stall`, see
  `docs/testing/device-testing.md`.
- Next action: #117 (the moon) is unblocked. Draw it from the real time, between
  the stars and the clouds, only when `light` is `.night`; `HeaderScene` leaves
  the moon out on purpose.
- Follow-ups: #118's wall-iPad checks cover this header.
- Docs updated: `CONTEXT.md` (Header scene, Motion), device testing, this file.

## Frame Home as a newspaper page (#105)

- Summary: Frame's Home (Glance and Active's Today) is the newspaper page of
  #104: a header fading from sky to paper (clock, weather, members), the date
  once on its lower edge, a twelve-hour strip, and the agenda beside a side
  column that exists only with content. The Today card and its 3–21 timeline
  are gone: the current or next event is a lit agenda row. Frame's theme, on
  every one of its screens, uses bundled Oswald, Bitter and Golos Text and the
  new paper, ink and teal. The city scene (#115), right rail (#106), date
  browsing (#107) and school content are later tickets.
- Files changed: `Frame.swift`, `GlanceScreen.swift`, `HomeParts.swift`, the
  side cards, `HomeLayout`, `Hestia/Fonts/`, `Config/Hestia-Info.plist`,
  `CONTEXT.md`, `THIRD_PARTY_NOTICES.md`, tests.
- Tests run: `./scripts/check.sh` green; RU and EN snapshots at 1024 × 768 and
  1194 × 834 with synthetic data.
- Risks: not seen on the wall iPad (iPadOS 16; there is no iOS 16 simulator
  here). The launch log line `frame fonts: all registered` confirms the faces.
- Next action: the next unblocked ticket of #104.
- Follow-ups: #118's wall-iPad checks cover this page.
- Docs updated: `CONTEXT.md`, `THIRD_PARTY_NOTICES.md`, this handoff.

## Frame Home design ready for implementation ([#104](https://github.com/tarakanof/Hestia/issues/104))

- Summary: the approved target for Frame Home covers the illustrated header,
  person selection, rotating school weeks, linked forecast and agenda, and
  calendar coverage. Its layout slice (#105, above) has shipped.
- Files changed: this handoff and the private design note. Local references
  under `~/Obsidian/Personal/Hestia/Specs/` are
  `2026-12-22-frame-home-design.md` and
  `attachments/2026-12-22-hestia-home-prototype.html` (visual reference).
- Tests run: documentation links and tracker references only. No app changes.
- Risks: the HTML contains private sample content and uses a demo weather
  feed. Keep it out of GitHub and use synthetic fixtures. Agents without the
  vault can work from #104 and the individual acceptance criteria.
- Next action: choose one unblocked ticket per PR. Independent starting points
  are #105 (layout), #111 (calendar coverage) and
  #114 (weather advice). Follow GitHub blocking links for the remaining work.
- Follow-ups: #118 closes the integration checks on the wall iPad. The
  pending #102 launch check below remains separate.
- Docs updated: design note, this handoff and #104. Update `CONTEXT.md` as
  each behavior lands.

## Verified free days told from old or missing calendars (#111)

A failed refresh, a calendar HA couldn't read, events kept from an earlier
launch and a person page not read yet all looked like, or said, a free day.

- Summary: `CalendarSource.read` returns a `CalendarRead`: the events and how
  each calendar went (read, in part, failed with what stands in).
  `CalendarModel` keeps a `CalendarLedger` beside its events (per calendar, the
  ranges read and when) and answers `coverage(of:only:family:now:)` with a
  `ScheduleCoverage`. Home, the person page and Calendar in every theme say
  "Nothing planned" only when it `isConfirmed`; otherwise `CoverageLine` says
  whose plans may be missing or from when they are. A calendar failing on the
  first read after a launch now keeps its kept events. The kept file holds when
  each calendar was confirmed (`KeptEvents.calendars`, nil in older files);
  its age limit, protection, backup exclusion, owner match and deletion are
  unchanged. No extra fetches.
- For #109 and the school tickets: join the timetable with
  `coverage.joined(with: ScheduleCoverage(parts: [.init(kind: .other, name: …,
  standing: .confirmed)]))`. The calendars-off message gives way when there are
  other plans to show.
- Files: `HestiaKit/…/Calendar/CalendarLedger.swift`, `ScheduleCoverage.swift`
  (new), `CalendarEvent.swift`, `HomeAssistantCalendar.swift`,
  `HACalendarAPI.swift`, `Family.swift`; `Hestia/App/CalendarModel.swift`,
  `CalendarKeep.swift`, `CalendarSources.swift`,
  `Hestia/Screens/CoverageNotice.swift` (new) and the Home, Calendar, person
  page and Family settings screens.
- Tests: `ScheduleCoverageTests`, `HomeAssistantCalendarTests`,
  `CalendarCoverageTests` (in `CalendarModelTests.swift`),
  `FileCalendarKeepTests`, `CoverageTextTests`, fourteen new snapshots.
  `check.sh`.
- Risks: a calendar still assigned in Settings › Family that HA no longer has
  says "may be missing" until it is turned off there (it is listed as
  "Unavailable calendar"). One failed refresh shows the line for a minute.
- Next action: install on the wall iPad and read `N of N calendars confirmed`
  in the log; then #112 and the other tickets blocked on this one.
- Follow-ups: none.
- Docs updated: this file, `CONTEXT.md` (Coverage), ADR 0008,
  `docs/testing/device-testing.md`.

## Weather advice (#114)

Frame Home's first weather slice: the note answers what to wear, whether to take
an umbrella, and when rain, snow or wind matters.

- Summary: `WeatherReport` carries wind (speed, gusts), cloud cover and hourly
  feels-like from Home Assistant and Apple Weather, each optional and checked.
  `WeatherNote` gives clothes, umbrella or hood, boots, rain/snow timing with a
  change from one to the other, strong wind and a clear change of temperature,
  over 12 hours by the clock. Gaps, a short forecast, missing wind and an old
  report are said, not guessed. Rules and thresholds: `docs/weather-advice.md`.
  `WeatherNoteView` picks one size for its lines and never cuts them.
- Files: `HestiaKit/…/Weather/{WeatherNote,WeatherReport,HAWeather,WeatherPeriods}.swift`,
  `Hestia/Platform/AppleWeather.swift`, `Hestia/Screens/WeatherParts.swift`,
  `Localizable.xcstrings`; tests `WeatherNoteTests` (new), `HAWeatherTests`,
  `WeatherReportTests`, `WeatherNoteTextTests` (new), `WeatherModelTests`,
  `ThemeSnapshotTests`.
- Tests: `check.sh`.
- Risks: Apple Weather's wind and clouds are mapped but not seen on a device.
  A source with only every third hour (some free integrations) reads "Rain
  forecast unavailable" or a short "No rain before …".
- Next action: #115 and #116 can use `now.wind`, `now.cloudCover`,
  `now.isDaylight` and the hours' fields.
- Follow-ups: none.
- Docs updated: `docs/weather-advice.md` (new), `CONTEXT.md`, this file.

## School timetables in Family settings (#108)

- Summary: Settings › Family › a member › School opens their **school
  timetable**: on or off, a known week and its shift, a preview of that week
  and the next, and a Monday–Friday grid per shift with its own times.
  `SchoolTimetable` (HestiaKit) holds the grids, the rotation
  (`shift(on:)`, `schoolDay(_:)`, `week(containing:)`), the editing steps and
  the validation (`problems`, `validated()`). `Family.timetables` keeps them by
  member ID inside the existing panel settings; `Family.validated()` drops
  those whose member is gone, and a damaged one decodes to none without
  touching the others or the family. It is saved by itself
  (`PanelSettingsModel.setTimetable`), not with the member's Save, so an open
  member draft can't overwrite it. `SettingsPage` takes an optional `cancel`,
  which replaces Back; the timetable asks before discarding changes.
- Files: `HestiaKit/…/Family/SchoolTimetable.swift` (new), `Family.swift`,
  `Hestia/Screens/SchoolSettings.swift` (new), `FamilySettings.swift`,
  `SettingsFrame.swift`, `PanelSettingsModel.swift`, `Localizable.xcstrings`;
  tests `SchoolTimetableTests` (new), `PanelSettingsTests`,
  `PanelSettingsModelTests`, `SettingsSnapshotTests`.
- Tests: `check.sh`; `l10n-missing.sh` prints nothing; EN and RU snapshots
  looked at; the page driven in the simulator (PR has the steps).
- Risks: an older Hestia drops the timetables on its next settings save.
  The keyboard over the grid is unchecked on iPadOS 16 (the wall iPad).
- Next action: #109 shows the lessons. Read `family.activeTimetable(of:)`
  (nil when off) and `schoolDay(_:)`; a lesson's `id` is its row's, so pair it
  with the day for an identity across days.
- Follow-ups: none.
- Docs updated: this file, `CONTEXT.md` (School timetable).

## Calendar kept across launches (#102)

Home's agenda was empty for about 2 s after every launch (2.04 s on the wall
iPad) and stayed empty when Home Assistant couldn't be reached at launch.

- Summary: after each good full read from HA, `CalendarModel` keeps Home's
  range of events (`KeptEvents`: server, time, range, events) through
  `CalendarKeep`; `FileCalendarKeep` writes `calendar.json` in Application
  Support, protected until first unlock and excluded from backups. On
  switching to HA (launch included) the model shows the kept events for that
  server, kept less than 7 days ago, in the part of today's Home range the
  kept range covers. They aren't a read: `hasLoaded` stays false and paging
  reads everything. Signing out
  of HA deletes the file; the iPad's own calendars and the pretend HA aren't
  kept. An unchanged read is kept again once the kept one is an hour old;
  every signed-out select deletes the file (also on a launch that starts
  signed out). The old "kept N events of Home's range" log line now reads "back to
  Home's range: N events, no fetch".
- Files: `Hestia/App/CalendarKeep.swift` (new), `CalendarModel.swift`,
  `CalendarSources.swift`, `HestiaKit/…/Calendar/CalendarEvent.swift`
  (Codable); tests `CalendarModelTests` (`CalendarKeepTests`),
  `CalendarSourcesTests`, `FileCalendarKeepTests` (new), `FakeKeep.swift`.
- Tests: `check.sh`.
- Risks: calendar contents now sit in a file on the iPad (they never leave
  it: no backup, deleted on sign-out). Kept events up to a week old can show
  while HA is down at launch.
- Next action: install on the wall iPad; after a launch the log shows
  "showing N kept events from M min ago" before "loaded N events".
- Follow-ups: none.
- Docs updated: this file, `CONTEXT.md` (Family calendars),
  `docs/testing/device-testing.md`.

## Calendar pages without a wait (#100)

The first wall log with #98's timing showed no stalls, but every move in
Calendar waited 0.8–1.1 s on Home Assistant, and a week already seen was
fetched again.

- Summary: Home's load (`CalendarModel.homeRange`) covers the agenda days and
  the current week's and month's pages, so opening Calendar today needs no
  fetch. The screen passes each page's neighbours (`browse(_:around:by:)`);
  they load behind the shown page, which keeps its events meanwhile. Paging
  reads only the parts of each range not loaded yet (`missing(_:from:)`) and
  keeps the rest, even when it overtakes another paging read; it reads
  everything only while the last full read is in flight (`fullLoad`), after
  a failure, or on another day. Leaving Calendar keeps Home's range locally
  and drops a paging read in flight, but refetches while a full read is.
  Home Assistant's per-calendar stand-in (`HomeAssistantCalendar.lastGood`)
  now keeps a calendar's events over the ranges it read in the last half
  hour (Home's is reread every five minutes), so a calendar failing after
  any amount of paging still shows its Home events.
- Files: `Hestia/App/CalendarModel.swift`, `Hestia/Screens/CalendarScreen.swift`,
  `HestiaKit/…/HomeAssistantCalendar.swift`, `HestiaTests/CalendarModelTests.swift`,
  `HomeAssistantCalendarTests.swift`.
- Tests: `CalendarModelTests` (this week's page with nothing to fetch,
  neighbours with the page, the shown page's events kept while they load,
  paging after a failure reads everything, fast paging reads only the new
  pages, a page next to Home's range reads only the missing week, leaving
  during a paging or a full read; ranges moved out of Home's range).
  `HomeAssistantCalendarTests` (earlier reads kept after another week, an
  event a re-read dropped is gone, Home's kept however many weeks are paged,
  a range not read for half an hour forgotten). `check.sh` green (655
  HestiaKit, 226 app).
- Risks: Home's load now reads about five weeks instead of seven days; a
  next event weeks away can show on Home's free card (it is the real next one).
- Next action: install, read `loaded … events` after `screen calendar` and
  `page …` in the wall log; then the main-functionality checks.
- Follow-ups: none.
- Docs updated: this file.

## Measuring speed on the wall iPad (#98)

The owner finds the wall iPad slow on taps and screen switches, scrolling and
animations, and start and wake (2026-12-17). Nothing measured it on the device.

- Summary: `FrameMeter` (HestiaKit) times display-link frames and returns log
  lines: a stall (0.25 s or more late) at once with the screen and display
  state, and a ten-minute summary of late frames by place. `StallWatch` (app)
  feeds it from a `CADisplayLink`: 60 Hz while Active, 4 Hz otherwise, paused
  in the background; it also logs the first frame's time after launch. Calendar
  and weather loads log their time. Leaving Calendar no longer fetches the
  agenda days again: the model drops the page's events locally when the agenda
  days are loaded and nothing is in flight.
- Files: `HestiaKit/…/Diagnostics/FrameMeter.swift` (new),
  `Hestia/Platform/StallWatch.swift` (new), `Log.swift` (`perf`),
  `RootView.swift`, `CalendarModel.swift`, `WeatherModel.swift`.
- Tests: `FrameMeterTests`, `CalendarModelTests` (leaving keeps the agenda
  days; refetches after midnight or with a load in flight).
- Risks: a 60 Hz display link while Active wakes the main thread each frame;
  the cost is small but not zero. Late frames include ones iPadOS itself
  delays.
- Next action: install on the wall iPad, read a day of `perf` lines, and file
  fixes for the worst places. Then the main-functionality checks: calendar,
  presence and states, to-dos and chores, offline and recovery.
- Follow-ups: the camera starts about every 4 s and takes about 1.5 s a frame
  (presence summary): look at its cost once stalls are known.
- Docs updated: this file, `docs/testing/device-testing.md` (speed lines).

## Paper and Dial House screen (#68)

The House screen was Frame's in every theme. Paper and Dial now draw their own,
with the same cards, areas, order, taps and Buttons / Dashboard switch.

- Summary: `HouseLook` holds each theme's colours, type and "on" mark, and the
  House views (`HouseHeader`, `HouseSections`, `HouseCard`, `HouseMessage`,
  `HouseModeSwitch`) take it. Paper: serif title and area names over hairlines,
  open hairline cards, an accent bar and tint with an accent icon ring when on,
  text tabs with an underline. Dial: dark, SF Rounded, dim caps area names,
  rounded tiles in the track colour, a warm amber ring and glow on the icon (and
  an amber number on a heating climate) when on, pills. `RootView` passes the
  theme. Frame's look is unchanged: its 142 snapshots match the old code's byte
  for byte (only `frame-night`, which draws the live clock, differed).
- Files: `Hestia/Screens/HouseLook.swift` (new), `HouseViews.swift`,
  `HomeAssistantScreen.swift`, `RootView.swift`, `ThemeSnapshotTests.swift`.
- Tests: snapshots `paper-house`, `paper-house-long-names`, `paper-house-empty`,
  `rail-paper-house`, `rail-paper-house-signed-out` and the same for Dial (en,
  ru), looked at. `check.sh` green (217 app).
- Risks: the HA dashboard (web view) keeps Home Assistant's own look in every
  theme.
- Next action: done; merged in PR #97 (2026-12-17). The owner's wall check
  found the same layout problems Frame had; Paper and Dial wait while Frame
  and speed come first.
- Follow-ups: #69, #70 (parked).
- Docs updated: this file, the design note (Paper and Dial screens).

## Stars toward a goal for a child's chores (#65)

Each chore Даша ticks earns a star toward one reward a parent sets in Home
Assistant (settled with the owner 2026-12-17: one goal set in HA, HA banks the
day at 04:00, celebrate and a parent resets, one star per chore).

- Summary: HA has `counter.dasha_stars`, `input_number.dasha_star_goal` (20),
  `input_text.dasha_star_reward` (empty) and `input_button.dasha_reward_given`
  with the automation «Даша: награда выдана (Hestia)» (resets the counter;
  tested 3 → 0), made 2026-12-17. Today's stars count from the last 04:00 or
  the last press, whichever is later, on the panel and in the banking. The 04:00
  automation «Даша: chores come back (Hestia)» first adds the chores completed
  since yesterday 04:00 to the counter (tested with made-up items: 0 → 2, then
  reset). The panel reads `completed` from each to-do item, follows the helpers
  over the to-do link (`ToDoModel.stars(for:)`), and shows a gold stars row on
  the chores card (her page and Home with her picked), a «Цель достигнута»
  card at the goal, and the celebration on the tick that reaches it.
- Files: `HestiaKit/…/Family/ChoreStars.swift` (new), `HAToDoAPI.swift`
  (`completed`), `Hestia/App/ToDoModel.swift`, `Hestia/Screens/FamilyViews.swift`,
  `RootView.swift`, `Localizable.xcstrings`, `docs/chores.md`, `CONTEXT.md`.
- Tests: `ChoreStarsTests`, `HAToDoTests` (completed), `ToDoModelTests
  .followsAChildsStarsWithTheirList`; snapshots `frame-person-big-stars`,
  `frame-person-big-goal-reached`, `rail-frame-today-picked-stars` (en, ru).
  `check.sh` green (640 HestiaKit, 215 app).
- Risks: a night HA is down at 04:00 loses that day's stars. The helpers
  are found by name only; a renamed helper shows no stars.
- Next action: done; merged in PR #96 after a simulator check against the real
  HA (2026-12-17). The owner's wall check is still open.
- Follow-ups: none planned.
- Docs updated: `docs/chores.md` (parents' guide), `CONTEXT.md`, this file,
  the design note (Stars toward a goal).

## Frame Home at the source's measurements (#94)

Side by side at the wall iPad's 1024 × 768, Home was the source (ha-frame-starter)
zoomed in about 1.2×, with big name chips in the body and an empty right column.
Now it takes the source's measurements and keeps the owner's layout (#91).

- Summary: the people are a column in the header's top right, as the source lists
  them: picture, name, where they are. A tap filters Home, and a long press opens
  their page. The header has two rules, one under the clock and weather and one
  under the people. The days keep the source's 533 pt width beside a 377 pt right
  column: the Countdown card in the source's style, then Home Assistant's
  messages as one navy card with a row and a Done each. Clock 120, temperature
  78, smaller hours, Today card, day headers and rows.
- Files changed: `GlanceScreen.swift`, `FamilyHome.swift` (`HomePeople` replaces
  the chips and `ChipFlow`), `HomeParts.swift`, `HomeMessages.swift`,
  `CountdownCard.swift`, `WeatherParts.swift` (credit size), `Frame.swift` (navy
  colours sampled from the source), `ThemedHomeTests.swift`.
- Tests run: `./scripts/check.sh` green (621 HestiaKit, 214 app); snapshots
  side by side with the source at 1024 × 768; simulator with the owner's data in
  Russian.
- Risks: Frame's people rows are 50 pt with up to three members, and share the
  header with more (37 pt at four, two columns from five, place hidden). They are
  no longer the 60 pt child target, which the top right of a wall panel never was.
  Paper and Dial keep their 60 pt strip.
- Next action: the owner's look on the wall iPad, then merge.
- Follow-ups: the source's door, windows and bins cards need Home Assistant
  entities this house doesn't have. The owner doesn't want a media (now playing)
  card.
- Docs updated: this file.

## Home Assistant's messages on Home (#90)

A message HA sends the panel (`notify.send_message` with the panel's notify
entity, or `notify.mobile_app_hestia`) is a card on Frame's Home, below the name
chips, until someone taps Done; elsewhere (other themes, other screens, Ambient)
the 30 s banner shows as before. The companion apps' `data.tag` replaces a card
and `clear_notification` with the tag removes it; the same text again is one
card. Kept in memory only (6 at most), so a restart starts empty. Messages over
1000 characters, titles over 200 and bad tags are dropped. Settings › Home
Assistant names the action.

- Files: `HestiaKit/.../PanelCommand.swift` (tag, clear, drop limits),
  `PanelMessages.swift` (new), `HAMobileApp.swift` (`notifyAction`);
  `Hestia/App/PanelControl.swift`, `Hestia/Screens/HomeMessages.swift` (new),
  `GlanceScreen.swift`, `ThemedScreens.swift`, `RootView.swift`, `SettingsSheet.swift`.
- Tests run: `./scripts/check.sh` green; snapshots `frame-glance-messages`,
  `rail-frame-today-messages`; simulator with the owner's HA: send, tag
  replace, clear_notification, Done; wall iPad: a card arrived and Готово took
  it away, and `notify.mobile_app_hestia` reaches it (tag + clear).
- Risks: Done on the dim Glance screen is untested on the wall iPad (presence
  showed nobody). A second Hestia in HA would take `notify.mobile_app_hestia`
  over; each device's own `notify.<name>` entity always works.
- Next action: pick the next issue (#78, #80, #84 or the presence check).
- Docs updated: this file.

## Frame Home as the owner laid it out (#91)

The owner's own layout after the prototype-like rebuild still read cramped:
the clock and weather across the top; the left a scroll of 7 days opened by a
colourful Today card (the event on now or next today, the picked member's own
first; else today's all-day event, "Nothing more today" or "Nothing planned
today" in deep indigo naming what comes next, with today's hours and the now-line);
the right the name chips (60 pt) that filter the days (`FamilyFilter`, shared
with the Calendar screen; a tap on Glance picks a chip) over a picked child's
chores, tickable with the celebration, or the countdown. The rail is icons only,
64 pt, in every theme. Paper and Dial Home are otherwise unchanged. #90 adds
Home Assistant's messages to the right side.

- Files: `Hestia/Screens/GlanceScreen.swift`, `HomeParts.swift`,
  `FamilyHome.swift` (`HomeNameFilter`, `ChipFlow`), `FamilyViews.swift`
  (`PersonToDoList` shared, `ToDoModel.personToDo`), the three rails,
  `RootView.swift`; `HomeLayout.ahead/today/free`; `CalendarModel.dayCount` 7.
- Tests run: `./scripts/check.sh` green; snapshots at 1024 × 768; simulator with
  the owner's HA: the filter, ticking and unticking Даша's chores on Home.
  Review (PR #92): 2 rounds, 5 findings fixed (chip tap vs long press, all-day
  today on the card, own event before shared, long names, a comment); simulator:
  long press opens the page without filtering, tap filters.
- Risks: the right side is empty below the chips until #90 when no countdown is set.
- Next action: #90 (Home Assistant's messages on the right).
- Docs updated: this file; design note "Home as the owner sees it".

## Calmer Frame Home (#84)

After the first wall check, Frame's Home shows one clock (the rail's hides on
HOME) and one date, a smaller toned temperature, today's list scrolling from the
event on now or next, and Countdown + Tomorrow on the right (all three replaced
above); the next days' weather is in the weather screen only. Member buttons
are 64 pt in every theme. Paper's and Dial's Home are otherwise unchanged.

- Tests run: `./scripts/check.sh` green; snapshots en/ru at 1024 × 768;
  simulator: scrolling and one tap on a member from Glance.
- Superseded by the prototype layout above.

## Summary

v1 design agreed (2026-12-08) and split into GitHub issues #1 (PRD) and #2–#11.
#3 added the project skeleton and the `cfgutil` device-testing loop.
#4 adds the display state machine (`HestiaKit/Sources/HestiaKit/DisplayState`),
the Ambient and Night clocks, placeholder Glance and Active screens, touch input
and per-state brightness. #7 adds presence (see "Presence (#7)" below).
#15 adds `os.Logger` messages (launch, scene, display state, brightness) and
`scripts/device.sh`, so agents check the wall iPad through its logs.
#6 part 1 adds the calendar: `HestiaKit/Sources/HestiaKit/Calendar` (today and
tomorrow grouping, the next event), `CalendarModel` + `EventKitCalendar` (access,
reload on `EKEventStoreChanged` and at midnight), and Frame-style Ambient (clock +
up next), Glance (clock, next event, today, tomorrow) and Night. Active shows the
Glance layout until the Calendar screens (Agenda / Week / Month, #6 part 2) exist.

- Design spec: `~/Obsidian/Personal/Hestia/Specs/2026-12-08-hestia-v1-design.md`
- Decisions: `docs/adr/0002`–`0007`
- Device loop: `docs/testing/device-testing.md` and `scripts/device.sh`
  (build, install, stream and collect the iPad's logs; #15)
- Parallel agents: one `Hestia <area>` simulator each, through `scripts/sim.sh`
  (`up`, `down`, `prune`); `scripts/tidy.sh` (post-merge hook) removes merged
  branches, stale worktrees and idle simulators; see AGENTS.md → Build & test

## Settings (#8 part 1)

Settings gets Brightness (a slider per display state, previewed live), Night
hours and Timeouts, kept in `PanelSettings` (HestiaKit, UserDefaults key
`panel.settings`) and applied at once through `DisplayModel.apply` and
`PanelSettingsModel.brightness(for:)`. Settings PIN › Change PIN (current PIN,
then the new one twice). Forgotten PIN: deleting and reinstalling Hestia clears
it (`PinRecovery`, a Keychain install mark; decision in the vault, `2026-12-09-settings-design.md`).
Areas add their Settings section as one line in `SettingsSheet`, with
the section in its own file.

- Files: `HestiaKit/Sources/HestiaKit/Settings/PanelSettings.swift`,
  `DisplayState/` (Glance brightness, `DisplayStateMachine.update`),
  `Hestia/App/PanelSettingsModel.swift`, `Hestia/App/PinChange.swift`,
  `Hestia/Screens/PanelSettingsSections.swift`, small edits in `SettingsSheet`,
  `RootView`, `HestiaApp`, `SettingsLock`, `Keychain`.
- Tests: `PanelSettingsTests`, `PanelSettingsStoreTests`,
  `DisplayStateSettingsChangeTests`, `PanelSettingsModelTests`,
  `DisplaySettingsWiringTests`, `PinChangeTests`, `PinRecoveryTests`.
- Risks: brightness levels still untried on the iPad (the simulator ignores
  them); PIN recovery works only once this build has run on the iPad (it sets
  the Keychain mark that tells a reinstall from an update).
- Next: EN/RU strings (#8 part 2), Paper and Dial themes (#14).

## Languages (#8 part 2)

Hestia's own text is in String Catalogs with English and Russian:
`Hestia/Localizable.xcstrings` (plural for "Try again in N minutes") and
`Hestia/InfoPlist.xcstrings` (permission prompts). Text built outside views
goes through `String(localized:)`. Dates follow the iPad's language and region.
How to add a string: `docs/localization.md`; `scripts/l10n-missing.sh` lists
strings without Russian (exit 1).

- Tests: `LocalizationTests` (formats with an explicit locale, so it passes in
  either test language).
- Risks: other threads' new strings stay English until someone adds Russian
  (`l10n-missing.sh` shows them).

## Language choice (#85)

**Summary.** Settings › Language (first section): System, English, Русский,
applied at once. `AppLanguage` (HestiaKit `Settings/`) keeps the iPad's
region, clock and units under the chosen language. `App/AppLanguage.swift`
holds the choice (`UserDefaults` `app.language`), `Bundle.app`, `Locale.app`
and `.appDateTime`; `RootView` puts `.appLanguage(_:)` on the panel and
Settings, which also rebuilds them, since text built in code doesn't follow the
environment. **New code must use `bundle: .app, locale: .app` and
`.appDateTime`** (`docs/localization.md`); `check.sh` fails otherwise. Log:
`language <system|en|ru>`.

**Tests run.** `./scripts/check.sh`; `scripts/l10n-missing.sh` prints nothing;
`LanguageTests` switches each theme's Home and Settings while on screen and
reads the drawing back with text recognition; every snapshot looked at with
the in-app choice set to ru, a sample with en in a ru run; the switch and a
restart in the simulator.

**Risks.** iOS 16 itself is unchecked (no runtime installed): that `Text`
follows the environment's locale there is the thing to look at on the wall
iPad.

**Next action.** Owner check on the wall iPad (steps in the PR); #85 stays open
until it passes.

## Themes (#14 part 1)

Settings › Theme switches between Frame (default), Paper and Dial at once
(`PanelSettings.theme`, `Theme` in HestiaKit). Ambient, Glance (and Active's
Today) and Night have a view per theme (`Hestia/Screens/Paper/`, `Dial/`,
`ThemedScreens.swift`); Dial's ring and timelines come from `DialLayout` in
HestiaKit. `ThemeSnapshotTests` draws each at 1024 × 768
(`TEST_RUNNER_HESTIA_SNAPSHOT_DIR=<folder>` keeps the pictures).

- #60: Paper's and Dial's Today show the current temperature (hidden without
  weather data); a tap opens the weather screen over Home, as on Frame
  (`PaperGlance` / `DialGlance` take `weather` and `openWeather`). Owner check
  on the wall iPad (Paper, then Dial) is still open.
- Follow-ups: Paper and Dial views for the weather screen; weather on Paper /
  Dial Ambient and Glance (#5); the button bar is still Frame-styled in every
  theme.

## Themed Calendar (#14 part 2, PR #35)

**Summary.** The Calendar screen (Agenda / Week / Month) follows the theme.
`CalendarScreen` hands one `CalendarShown` to `ThemedCalendar`, which picks
`CalendarContent` (Frame), `PaperCalendar` or `DialCalendar`; swipe paging is
shared. Dial's Agenda and Week are stacked day timelines; its Month is rings,
one segment per event. HestiaKit adds `Agenda.shown`, `CalendarLegend.entries`,
`DialLayout.segments` and `DialLayout.lanes`. Design note:
`~/Obsidian/Personal/Hestia/Specs/2026-12-13-themed-calendar-design.md`.

**Files changed.** `Hestia/Screens/CalendarScreen.swift`, `Paper/PaperCalendar.swift`,
`Dial/DialCalendar.swift`, `Dial/DialScreens.swift` (timeline labels, lanes),
`RootView.swift`, `HestiaKit/.../Calendar/CalendarLegend.swift`, `WeekLayout.swift`,
`Themes/DialLayout.swift`, tests, `Localizable.xcstrings` (Russian for the
calendar screen), `CONTEXT.md`.

**Tests run.** `./scripts/check.sh` green (414 HestiaKit, 139 app tests);
snapshots of every calendar page in every theme, English and Russian. Not
looked at on the wall iPad (optional steps in PR #35).

**Risks.** `ImageRenderer` can't draw a `ScrollView`, so snapshots turn the
Agenda's scrolling off (`calendarScrolls`); a scroll bug wouldn't show there.
Building the app re-syncs the String Catalogs with every string missing
Russian: revert that churn before committing.

## Motion (#36)

**Summary.** Display states cross-fade (0.6 s, into Night 1.5 s), the button
bar's screens and Agenda / Week / Month cross-fade, Calendar pages slide the way
the dates run, clock digits roll, the line for now glides and new events fade
in. Reduce Motion turns slides into fades and switches the live details off.
The rules are in `Hestia/Screens/Motion.swift`; the themes share
`CalendarPages`.

**Files changed.** `Motion.swift`, `RootView.swift`, `CalendarScreen.swift` and
the theme screens, `CalendarPage.change(to:)` (HestiaKit), `CalendarModel.browse(_:by:)`
and `HADashboardModel.show/hide(by:)` (a screen fading out can't undo what the
new one asked for), tests, `CONTEXT.md`.

**Tests run.** `./scripts/check.sh` green (417 HestiaKit, 147 app tests);
simulator recordings of paging, tabs, Ambient → Active and Reduce Motion. Idle
CPU between minutes matches `main`; the minute's digit roll adds about 0.6 s of
CPU on the simulator.

**Risks.** SwiftUI keeps the transition a view was inserted with, so the page
direction is a reference each page reads while it moves (`PageDirection`). Not looked
at on the wall iPad; the digit roll may stutter there.

**Next action.** Owner check on the wall iPad (the #36 PR's steps).

**Follow-ups.** A ticked to-do strikes through and fades: with #37.

## Frame Week header (#44)

**Summary.** The mode buttons keep one line each. When the title and subtitle
don't fit side by side, the subtitle goes under the title, which scales down;
the header has a fixed height so the buttons stay put.

**Files changed.** `Hestia/Screens/CalendarScreen.swift`,
`HestiaTests/CalendarHeaderTests.swift`, `HestiaTests/ThemeSnapshotTests.swift`
(`frame-week-across-months`).

**Tests run.** `./scripts/check.sh` green; snapshots looked at in en and ru.

**Risks.** The Frame week and Russian agenda grids are a little shorter. Not
looked at on the wall iPad. **Next action.** None. **Follow-ups.** None.
**Docs updated.** This file.

## Frame Calendar like ha-frame-starter (#53)

**Summary.** Frame's Calendar offers DAY · 3 DAYS · WEEK · MONTH, then
‹ TODAY › (in ink while it leads back to today). Day and 3 days start on the
day shown and page by one or three days, on the Week's time grid
(`WeekLayout.make(days:)`). A tapped event (grid block, all-day label or month
row) opens a read-only card: owner dot and name, serif title, day and times,
place, Close; it closes on a page change or when the event goes away.
`CalendarEvent.location` comes from EventKit and HA (`location`, blank is nil).
Each theme lists its views (`Theme.calendarModes`); a view the theme lacks
shows as its Week (Frame has no Agenda now; Paper and Dial no Day / 3 days).
The screen reads its page only through `CalendarPage.shown(in:)`, so a page
browsed before a theme change moves to the new theme's view (review 1.1).
The header tightens its buttons below 900 pt, which includes the page beside
#49's rail.

**Files changed.** `HestiaKit/.../Calendar/CalendarPage.swift`, `WeekLayout.swift`,
`CalendarEvent.swift`, `HomeAssistant/HACalendarAPI.swift`, `Themes/Theme.swift`,
their tests; `Hestia/Screens/CalendarScreen.swift` (header, time grid, month,
event card; Frame's Agenda page removed), `Paper/PaperCalendar.swift`,
`Dial/DialCalendar.swift`, `Platform/EventKitCalendar.swift`,
`App/SampleEvents.swift` (places), `Localizable.xcstrings`,
`HestiaTests/EventCardTests.swift`, `CalendarHeaderTests.swift`,
`ThemeSnapshotTests.swift`, `CONTEXT.md`, `THIRD_PARTY_NOTICES.md`.

**Tests run.** `./scripts/check.sh` green (468 HestiaKit, 173 app tests);
snapshots of Day, 3 days, Week, Month and the event card in en and ru, at
1024 pt and beside the rail (`rail-frame-*`). Review (PR #58): round 1 one should-fix,
fixed; round 2 clean; Codex found the same issue.

**Risks.** Snapshots can't tap, so opening and closing the card is checked
only by hand. Not looked at on the wall iPad. Frame users who last chose
Agenda now land on Week.

**Next action.** Owner check on the wall iPad (the PR's steps).

**Follow-ups.** None.

**Docs updated.** `CONTEXT.md` (calendar views, event card), this file,
`THIRD_PARTY_NOTICES.md`.

## Russian catch-up (#40)

**Summary.** Russian for every string merged without it, including text built
as a plain `String` (weather words, ages, problems, HA button states), which
`l10n-missing.sh` can't see; it now goes through `String(localized:)`. Both
String Catalogs are synced, so a build no longer churns them.

**Files changed.** `Hestia/Localizable.xcstrings`, `InfoPlist.xcstrings`,
`Hestia/Screens/Weather*.swift` and a few other views and models,
`HestiaTests/LocalizationTests.swift`, `docs/localization.md`.

**Tests run.** `./scripts/check.sh`, `scripts/l10n-missing.sh`; Glance, Weather,
Home Assistant and Settings looked at in Russian in the simulator.

**Risks.** A new plain `String` literal still slips past the script.

## House screen (#55)

**Summary.** The Home Assistant screen is **House**: the chosen entities as
cards in a section per HA area (`HAAreas`, read from the area, entity and device
registries over the buttons' WebSocket on each connection), **Other** for the
rest. `HouseLayout` (HestiaKit) groups them and places the sections in up to
three columns for the width it is given, so the #49 rail needs no change here.
Climate and numeric sensors show a big number; the fill turns warm when on.

**Files changed.** HestiaKit: `HomeAssistant/HAAreas.swift`,
`HouseLayout.swift` (new), `HAEntity.swift` (`showsOn`, `reading`),
`HAEntityClient.swift`, `HAEntityLink.swift` (`areas()`), tests. App:
`Screens/HouseViews.swift` (new), `HomeAssistantScreen.swift`, `Frame.swift`,
`App/HAButtonsModel.swift`, `Localizable.xcstrings`, tests;
`THIRD_PARTY_NOTICES.md`.

**Tests run.** `./scripts/check.sh`; `scripts/l10n-missing.sh`; snapshots
`frame-house*` looked at in en and ru.

**Risks.** The registry commands are untried against a real HA (checked against
HA's source: none needs an admin). Tapping cards isn't covered by snapshots.

**Next action.** Owner check on the wall iPad with real entities (the #55 PR's steps).

**Follow-ups.** None.

**Docs updated.** `CONTEXT.md` (House), this file.

## Frame Home (#50)

**Summary.** Frame's Glance and Active's Today are rebuilt on ha-frame-starter's
home page (`CONTEXT.md` › Home): the clock and weather over a thick rule, with
every other hour for twelve hours (rain tinted, a temperature curve behind);
the current or next event as a big card ("Now, 40 min left", "In 1 h 55 min",
"Tomorrow, 09:00") with whose it is, the day's all-day event as a tag and a
3–21 timeline with NOW; then today and the coming days with events (ALL DAY,
NOW in red, an initial disc, a star for shared calendars, the place in grey,
finished events faded), running off the bottom with a fade. The right column
keeps the next days' weather. The agenda now loads five days
(`CalendarModel.dayCount`), not two. With nothing to come, a quiet "Nothing
coming up" card shows today's timeline, only once the calendars were read
(`CalendarModel.hasLoaded`) and the days hold no events at all. Whose an event
is comes from `Family.whose` (HestiaKit): a member's calendar, else Everyone
for a shared one, else the calendar's name.

Slots for the next issues: `GlanceContent.people` (an optional view at the
right of the top row, for #51) and `HomeCardColumn` (Countdown, #52, goes
above the weather card). How Home opens Weather is unchanged: it opens #54's
weather screen.

**Files changed.** `HestiaKit/Sources/HestiaKit/Home/HomeLayout.swift` (new:
lead wording, timeline, hour columns, curve) and its tests;
`Hestia/Screens/GlanceScreen.swift` (rewritten), `HomeParts.swift` (new),
`ThemedScreens.swift` and `RootView.swift` (the family goes to Home),
`HestiaKit/.../Family/Family.swift` (`EventOwner`, `Family.whose`),
`WeatherOnScreens.swift` (`GlanceWeather` gone), `CalendarModel.swift`,
`Localizable.xcstrings`; `ThemeSnapshotTests` (`frame-glance-*`,
`rail-frame-today-*`), `LocalizationTests`, `CalendarModelTests`.

**Review.** PR #63: round 1 (pr-review + Codex) found 5, all fixed; round 2
re-check clean.

**Tests run.** `./scripts/check.sh`; `l10n-missing.sh` prints nothing; the Home
snapshots looked at in English (24- and 12-hour) and Russian.

**Risks.** Five days of events are loaded instead of two (more HA calendar
traffic per refresh, still one request per calendar). Long Russian lead lines
shrink to 75 % before they cut off. Not yet seen on the wall iPad.

**Next action.** Owner check on the wall iPad (the PR's steps), then #51 and #52.

**Follow-ups.** #51 People column, #52 Countdown card.

**Docs updated.** `CONTEXT.md` (Home, Glance), this file.

**Next-event card (#79).** The card's 3–21 bar is always today's
(`HomeLayout.cardTimeline`): an event on another day is named by the line over
its title and gets no pill. Tests: `HomeCardTimelineTests`, the
`frame-glance-tomorrow-afternoon` snapshot. Simulator only; no owner step.

## Weather over Home (#54)

**Summary.** The Weather screen is gone; a tap on Home's weather opens a
**panel** over Home, right of the rail: now, four day periods (dry, or chance
and amount), the next 24 hours with a temperature line and rain bars, the next
days and today's rain. × or a rail item closes it, as does leaving Active.
`PanelScreen.weather` stays, so Home's tap and HA's `wake` are unchanged.
Forecasts now carry rain amounts (`precipitationAmount`, mm): Apple Weather's,
or HA's `precipitation` in the entity's `precipitation_unit` (another unit
drops the amounts). Sunrise, sunset and the serif note are no longer in it.

**Files changed.** HestiaKit: `Weather/WeatherPeriods.swift` (new),
`WeatherReport.swift`, `HAWeather.swift`, `WeatherRefresh.swift` (`range`,
`rain` text), tests. App: `Screens/WeatherWindow.swift` (since deleted; it replaced
`WeatherScreen.swift`), `RootView.swift`, `Motion.swift`,
`Platform/AppleWeather.swift`, `App/DebugOptions.swift`,
`Localizable.xcstrings`, tests; `CONTEXT.md`.

**Tests run.** `./scripts/check.sh` green; `l10n-missing.sh` prints nothing;
`rail-frame-weather*` snapshots looked at in en and ru; opened and closed by
tap in the simulator.

**Risks.** Not looked at on the wall iPad, and rain amounts are untried against
a real HA and WeatherKit.

**Next action.** Owner check on the wall iPad (the #54 PR's steps).

**Follow-ups.** #60 (a way to open it from Paper and Dial).

**Docs updated.** `CONTEXT.md` (weather screen, Day period), this file.

## Frame rail (#49)

**Summary.** While Active, a rail down the left edge (`PanelRail`,
`RailLayout`) replaces the bottom button bar: HOME, CALENDAR, HOUSE, SETUP and
a small clock. Weather left the navigation: a tap on Frame Today's weather or
its "Next days" card opens the Weather screen. Screens get 929 pt instead of
1024, so Home's weather header, the Weather screen and the Calendar headers
were tightened to fit, in English (12-hour too) and Russian.

**Files changed.** `Hestia/Screens/PanelRail.swift` (new; `PanelBar.swift`
gone), `RootView.swift`, `GlanceScreen.swift`, `ThemedScreens.swift`,
`Weather*.swift`, the three Calendar headers, `Localizable.xcstrings`;
`ThemeSnapshotTests` (`rail-` pictures), `CalendarHeaderTests`,
`DisplayWiringTests`.

**Tests run.** `./scripts/check.sh` green; `l10n-missing.sh` prints nothing;
`rail-` snapshots looked at in en and ru; a recorded simulator pass through
the screens.

**Risks.** Paper and Dial have no weather on Today, so their Weather screen is
only reachable by HA's `wake` command until #54 or their own issues. With no
weather report, Home has nothing to tap (Settings › Weather still shows why).

**Next action.** Owner check on the wall iPad (the #49 PR's steps), then #50 and
#54.

**Follow-ups.** #54 replaces the Weather screen with an overlay over Home.

**Docs updated.** `CONTEXT.md`, `THIRD_PARTY_NOTICES.md`, `docs/setup-guide.md`,
this file.

## Files changed (#4)

- `HestiaKit/Sources/HestiaKit/DisplayState/`, its tests
- `Hestia/RootView.swift`, `Hestia/App/`, `Hestia/Platform/`, `Hestia/Screens/`
- `HestiaTests/DisplayWiringTests.swift`

## Files changed (#15)

- `Hestia/Platform/Log.swift`, `Hestia/App/DisplayModel.swift`,
  `Hestia/Platform/ScreenBrightness.swift`, `Hestia/RootView.swift`,
  `Hestia/HestiaApp.swift`, `HestiaTests/DisplayWiringTests.swift`
- `scripts/device.sh`, `.gitignore`, `AGENTS.md`, `docs/testing/device-testing.md`

#9 part 1 adds the Home Assistant sign-in: `HestiaKit/Sources/HestiaKit/HomeAssistant`
(`HAServer` address rules, `HAAuth` OAuth requests and strict token parsing,
`HASession` token renewal and authorized requests), `HomeAssistantModel`, the
Keychain store, the system login sheet, and a Settings sheet (hold the top-right
corner 2 s) behind a PIN (`PinGuard` in HestiaKit, `SettingsLock` in the app). While open,
Settings keeps the panel awake by its own use (`SettingsIdle`: typing never reaches
Hestia as a touch) and closes and locks after 5 quiet minutes. The `client_id` page lives on the `gh-pages` branch.

## Files changed (#9 part 1)

- `HestiaKit/Sources/HestiaKit/HomeAssistant/`, its tests
- `HestiaKit/Sources/HestiaKit/Settings/PinGuard.swift`, `SettingsIdle.swift`, their tests
- `Hestia/App/SettingsLock.swift`, `Hestia/Platform/Keychain.swift`, `HestiaTests/SettingsLockTests.swift`
- `Hestia/App/HomeAssistantModel.swift`, `Hestia/Platform/HomeAssistantPlatform.swift`,
  `Hestia/Screens/SettingsSheet.swift`, `Hestia/RootView.swift`, `Hestia/Platform/Log.swift`
- `Config/Hestia-Info.plist` (local networking), `Hestia.xcodeproj/project.pbxproj`
- `HestiaTests/HomeAssistantModelTests.swift`
- `gh-pages` branch: `index.html` (client_id page)

## Files changed (#6 part 1)

- `HestiaKit/Sources/HestiaKit/Calendar/`, its tests
- `Hestia/App/CalendarModel.swift`, `Hestia/App/DebugOptions.swift`,
  `Hestia/Platform/EventKitCalendar.swift`, `Hestia/Platform/Log.swift`
- `Hestia/Screens/` (Frame, Glance, Ambient, Night; ClockView and
  PlaceholderScreen removed), `Hestia/RootView.swift`
- `HestiaTests/CalendarModelTests.swift`

## Weather (#5)

#5 adds weather on Ambient (the serif note, temperature, condition, high/low),
Glance (temperature, the next six hours with rain shaded, "Next days" bars) and
the Weather screen behind the Weather button (now, 24 hours, the week).

- `HestiaKit/Sources/HestiaKit/Weather/`: the model (`WeatherReport`, conditions
  in Celsius), `WeatherNote` ("Coat. Rain from 18:00."), `WeatherRefresh` (every
  20 min, retry after 5 min, stale mark after 40 min, dropped after a day),
  `WeatherSourceChoice` (Automatic = Home Assistant when signed in, else Apple
  Weather), `WeatherText`, and `HAWeatherSource` (entity state + the
  `weather.get_forecasts` action with `return_response`; home location from
  `/api/config`; fails closed).
- App: `WeatherModel` (refresh, fallback, cache in Application Support,
  settings in UserDefaults `weather.settings`), `AppleWeather` (WeatherKit),
  `CityFinder` (forward geocoding, no location permission), Settings › Weather
  (source, HA entity, city). Debug: `-sample-weather`.
- WeatherKit: `Config/Hestia.entitlements` adds `com.apple.developer.weatherkit`.
  Apple Weather also needs the WeatherKit App Service on the App ID (owner, in
  the developer portal); until then Automatic uses Home Assistant's weather.
- Apple Weather's mark shows wherever its data does; its legal page opens from
  the Weather screen ("Other data sources") in an in-app Safari view.

Files changed (#5): `HestiaKit/Sources/HestiaKit/Weather/`, its tests,
`Hestia/App/WeatherModel.swift`, `WeatherWiring.swift`, `DebugOptions.swift`,
`Hestia/Platform/AppleWeather.swift`, `WeatherNames.swift`, `CityFinder.swift`,
`Log.swift`, `Hestia/Screens/Weather*.swift`, `AmbientScreen.swift`,
`GlanceScreen.swift`, `SettingsSheet.swift`, `RootView.swift`,
`Config/Hestia.entitlements`, `Hestia.xcodeproj/project.pbxproj`,
`HestiaTests/WeatherModelTests.swift`.

Follow-ups (#5): move `weather.settings` into #8's `PanelSettings`; the legal
page's Safari view lets someone browse the web from the panel (Single App Mode
still keeps them in Hestia); the Night screen shows no weather yet.

## Calendar from Home Assistant (#18, PR stacked on #20)

`HestiaKit/Sources/HestiaKit/HomeAssistant/HACalendarAPI.swift` (strict parsing
of `/api/calendars` and `/api/calendars/<id>`), `HomeAssistantCalendar` (a
`CalendarSource` over the signed-in `HASession`), `Calendar/CalendarPalette.swift`
(colour per calendar). In the app, `CalendarSources` picks HA while signed in and
EventKit otherwise, before the first load (no iPad calendar prompt on a panel
linked to HA); `CalendarModel` polls HA every 5 minutes (1 minute after a
failure) on its own loop. Settings › Calendars picks colours. Debug launch
argument `-sample-home-assistant` signs in to a pretend HA that serves the
sample family as HA JSON. Live check against the test HA: signed in as
`hestia-panel`, `loaded 2 events` from the demo calendars. Polling instead of
the WebSocket: ADR 0008, update 2026-12-09. After review round 1: one failing
HA calendar no longer blanks the others (`N calendars could not be read` in the
log), HA refusing the refresh token signs the panel out and falls back to the
iPad, and each new HA link starts with an empty cache.

## Calendar screens (#6 part 2, PR stacked on #26)

The Calendar button opens `Hestia/Screens/CalendarScreen.swift`: Agenda (7 days
in two columns, empty days left out), Week (time grid, overlapping events side
by side, all-day row, red line for now) and Month (whole weeks, "+ n more"), in
the Frame theme (prototype variant D). Arrows or a sideways swipe page through
weeks and months; Today comes back; the view last used is remembered. Paging
and layout live in HestiaKit (`Calendar/CalendarPage.swift`,
`Calendar/WeekLayout.swift`, `Agenda.columns`). `CalendarModel.browse(_:)`
loads the page on screen on top of today and tomorrow, and drops it when the
screen closes.

#22 adds native buttons for chosen Home Assistant entities:
`HAEntityClient` (behind the small `HAEntityLink` protocol: `states()`,
`subscribe`, `callService`) runs on the shared `HAWebSocket` from #23.
`HAEntity.swift` holds states, compressed `subscribe_entities` events, tap
actions and the 12-button list. Also `HAButtonsModel`, the Home Assistant
screen (`HomeAssistantScreen`, replacing its `ComingScreen`) and Settings ›
Home Assistant › Buttons (`HAButtonsSettings`). The socket connects only while
the screen or Settings needs it. A refused token is expired
(`HASession.expireAccessToken`, from #33), so the next try renews it; after a
second refusal in a row the feed stops, since HA bans an address after
too many failed logins.

## Files changed (#22)

- `HestiaKit/Sources/HestiaKit/HomeAssistant/HAEntityLink.swift`,
  `HAEntityClient.swift`, `HAEntity.swift`, `HASession.swift`
  (`expireAccessToken`), their tests
- `Hestia/App/HAButtonsModel.swift`, `Hestia/App/HomeAssistantModel.swift`
  (`live(session:transport:)`, `recheck`), `Hestia/Screens/HomeAssistantScreen.swift`,
  `Hestia/Screens/HAButtonsSettings.swift`, `Hestia/Platform/Log.swift`
  (`ha-buttons`), `Hestia/RootView.swift`, `Hestia/Screens/SettingsSheet.swift`,
  `HestiaTests/HAButtonsModelTests.swift`

#10 adds the Home Assistant dashboard on the same screen (Buttons / Dashboard
switch): `HADashboardModel` loads `?external_auth=1` in a `WKWebView` and answers
the frontend's `getExternalAuth` with `HASession.accessGrant(for:renew:)`, only for
the main frame on the signed-in server's origin. `revokeExternalAuth` is refused:
signing out stays behind the Settings PIN. Main-frame navigation stays on the
server, new windows are blocked, load errors show **Try Again**, and the web view
is released 2 minutes after it leaves the screen, or at once when the sign-in
changes. Settings › Home Assistant › Dashboard takes the dashboard's path.

## Files changed (#10)

- `HestiaKit/Sources/HestiaKit/HomeAssistant/HADashboard.swift`, `HASession.swift`
  (`accessGrant`), their tests
- `Hestia/App/HADashboardModel.swift`, `Hestia/Screens/HADashboardView.swift`,
  `Hestia/Screens/HomeAssistantScreen.swift` (mode switch), `Hestia/RootView.swift`,
  `Hestia/Screens/SettingsSheet.swift`, `HestiaTests/HADashboardModelTests.swift`

## Tests run

- #6: `./scripts/check.sh` green (54 HestiaKit, 13 app tests). Simulator: the
  calendar prompt, the empty state, sample data (`-sample-calendar
  -simulate-person`), and an event added in the Calendar app appearing in Hestia
  without a relaunch.
- #5: `./scripts/check.sh` green (150 HestiaKit with 2 live ones skipped, 50
  app tests). Simulator: sample weather on Ambient, Glance and the Weather
  screen; the throwaway Home Assistant's demo weather; the Apple Weather
  problem line while WeatherKit is off for the App ID.

- `./scripts/check.sh`: HestiaKit and app tests green in the iPad (A16) simulator.
- Simulator: Ambient → tap → Active → Glance (2 min) → Ambient (2 more min).
  Since #7 the simulator has no camera, so presence is off and Active falls
  back straight to Ambient; launch with `-fake-camera` to get Glance.
- iPad (#15): `scripts/device.sh run` installed the build; `scripts/device.sh
  logs` showed `launch`, `scene active`, `brightness 0.25`, `state ambient ->
  active on touch`, `brightness 0.80`.

## Risks

- Brightness levels are untried on hardware (the simulator ignores them).
- 2 GB RAM on the target iPad: web view + camera + SwiftUI; measure early (#7).
- After an install someone taps the Hestia icon once. Single App Mode didn't
  relaunch Hestia after a reinstall or restart in a first try (#11); keep it off
  while developing.
- HA OAuth `client_id` needs a public page (GitHub Pages) with the redirect link (#9).
- Apple Weather needs the WeatherKit App Service on the App ID (owner, developer
  portal); until then Automatic uses Home Assistant's weather.

## Setup guide (#11)

`docs/setup-guide.md` (spare iPad → locked panel) and `scripts/kiosk.sh`
(supervise, Wi-Fi, Single App Mode, restart). Tests run: `bash -n`, `kiosk.sh
help` and `status`; CI runs `check.sh`. Risks: Single App Mode failed to
relaunch Hestia after a restart on 2026-12-08 and has not been retried; the
Apple Configurator window path and the battery automation are untried.
Next action: the owner's restart test (guide, Part 6), then close #11.

## Next action

State on 2026-12-13: v1's PRs are all merged. The real-HA sign-in on the wall
iPad passed (as the non-admin user `hestia-panel`): device registered, four
sensors in HA, push channel open, HA weather and calendars loaded. Next, in
order: settle the open questions in
`~/Obsidian/Personal/Hestia/Specs/2026-12-13-family-and-motion-design.md`,
then #37 (to-do lists; the owner creates per-person Local To-do lists first),
#38 (family members), #39 (chores), #36 (animations). #11 (setup guide) has a
started branch `feat/11-kiosk-setup`. About 60 strings still lack Russian
(`scripts/l10n-missing.sh`).

## Follow-ups

- #8: touches on the system keyboard are in another window and don't restart the
  Active timeout.
- Optional: connect Xcode's MCP bridge (`xcrun mcpbridge`) to agent sessions.
- Frame fonts are system stand-ins (compressed SF, New York serif); bundling
  Archivo / Instrument Serif needs a follow-up issue.
- Debug launch arguments: `-sample-calendar` (fictional events),
  `-simulate-person` (the fake camera showing a person, so Glance),
  `-fake-camera` (frames from `Library/Caches/fake-camera.txt`: `person`,
  `nobody`, `dark`) and `-presence-overlay`; Release builds ignore them.
- Write the repo's review profile, `docs/agents/pr-review.md`.

## Presence (#7, PR #25)

Summary: `HestiaKit/Sources/HestiaKit/Presence` (`PresencePolicy`: interval per
display state, darkness skip, debounce, brightness guard; `PresenceMonitor`:
the loop) and `DisplaySettings.presence` (`off` → touch only, Active back to
Ambient; `dayAndNight` → a person seen wakes Night into Glance). App:
`FrontCamera` (one frame per round, Vision body then face), `PresenceModel`
(permission after the calendar prompt, switches in `UserDefaults`),
Settings › Presence, `FakeCamera` for the simulator.

Files changed: `HestiaKit/Sources/HestiaKit/Presence/`, `DisplayState/`, their
tests; `Hestia/App/PresenceModel.swift`, `Hestia/Platform/FrontCamera.swift`,
`FakeCamera.swift`, `MemoryFootprint.swift`, `Log.swift`,
`Hestia/Screens/PresenceSection.swift`, `SettingsSheet.swift`,
`Hestia/RootView.swift`, `Hestia/App/DisplayModel.swift`, `DebugOptions.swift`;
`HestiaTests/PresenceModelTests.swift`, `AppConfigurationTests.swift`; `CONTEXT.md`.

Tests run: see PR #25.

Risks: thresholds (3 s interval, darkness 0.06, body confidence 0.5) untried
on the iPad; camera duty about 1 s in 4 (heat, memory: a summary line with
the memory footprint is logged every 10 minutes); Glance at night (opt-in)
uses the Active brightness.

Next action: the owner's iPad check in PR #25, then tune the defaults from
the log.

Follow-ups: move the switches into #8's `PanelSettings` and add the sample
interval; a night Glance brightness (#8); presence as an HA occupancy sensor
(#9 part 2).

## Docs updated

- `CONTEXT.md` (night hours and timeout rules; family calendars from HA),
  ADR 0008 (supersedes the calendar part of ADR 0005), this handoff.

## HA device (#9 part 2, PR #23)

**Summary.** After sign-in the panel registers as a Home Assistant mobile_app
device named **Hestia** and reports four sensors: `sensor.hestia_battery_level`,
`binary_sensor.hestia_charging`, `binary_sensor.hestia_presence` (always off until
#7) and `sensor.hestia_display_state`. Changes go out after a 5 s throttle, failures
retry with backoff, and the network coming back re-sends everything. A registration
deleted in HA (410, or an empty 200 until HA restarts) is made again. Sign Out forgets
the registration; the device stays in HA. `HAWebSocket` is the shared client for HA's
WebSocket API (#21, #22). Decisions (no payload encryption, the signed-in address
only, a stable device ID): `~/Obsidian/Personal/Hestia/Specs/2026-12-09-ha-device-design.md`.

**Files changed.**
- `HestiaKit/Sources/HestiaKit/HomeAssistant/`: `HAWebSocket.swift`,
  `HAWebSocketURLSession.swift`, `JSONValue.swift`, `HAMobileApp.swift`,
  `HAPanelSensors.swift`, `HAPanelDevice.swift`; their tests and `FakeWebSocket.swift`
- `Hestia/Platform/PanelDevicePlatform.swift` (Keychain registration and device ID,
  battery, network watch), `Hestia/App/PanelFeed.swift`
- `Hestia/App/HomeAssistantModel.swift` (`live()`, device start/forget),
  `Hestia/App/DisplayModel.swift` (`personSeen`), `Hestia/Platform/Log.swift`
  (`sensors sent`), `Hestia/RootView.swift`, `Hestia/Screens/SettingsSheet.swift`
  ("Panel device" row), `HestiaTests/HomeAssistantModelTests.swift`

**Tests run.** See PR #23 and `~/Obsidian/Personal/Hestia/Specs/2026-12-09-ha-device-tests.md`.

**Risks.**
- The battery level is untried on hardware (the simulator reports none).
- Sign Out leaves the device in HA; the owner deletes it there if it should go.
- Payloads aren't encrypted: on plain HTTP, the home network sees the sensor values
  (as it already sees the token).

**Next action.** Owner check on the wall iPad (PR #23's steps), then #21 (PR stacked on #23).

**Follow-ups.** Sync enabled/disabled sensors from HA's `get_config` (`entities`).

## HA controls the panel (#21, stacked on PR #23)

**Summary.** Home Assistant sends the panel commands as notifications to
`notify.mobile_app_hestia`. Hestia receives them over HA's local push channel, a
WebSocket subscription (`mobile_app/push_notification_channel`) that is open while
Hestia runs, so no Apple push certificates are needed. The registration sets
`app_data.push_websocket_channel`. The `message` names the command:

| Command | Effect |
|---|---|
| `wake` | Active, on the screen in `data.screen` (today, calendar, weather, dashboard) when given |
| `sleep` | Ambient |
| `night` | Night until night hours end |
| `day` | Ends Night until the next night hours |
| `brightness` | `data.level` 0–100, held until the display state next changes |
| `reload` | Does nothing until #10 |

Any other message shows as a 30 s banner (title in caps; text cut to 300
characters, the title to 80); a tap dismisses it. A command with a bad option is
dropped (`command ignored: malformed`). Each notification is confirmed. The log
names the command only, never the banner's text.

**Files changed.**
- HestiaKit: `HomeAssistant/PanelCommand.swift`, `HomeAssistant/HAPushListener.swift`,
  `HAPanelDevice.registerAgain()`, `DisplayState` inputs `.wake/.sleep/.startNight/.endNight`
  and the machine's Night overrides; tests `PanelCommandTests.swift` (with the
  listener's), `DisplayCommandTests.swift`
- App: `Hestia/App/PanelControl.swift`, `Hestia/Screens/BannerView.swift`,
  `DisplayModel.wake(on:)`, `HomeAssistantModel.listen(apply:)`, `RootView.swift`
  (banner overlay, brightness override), `Log.swift`; `HestiaTests/PanelControlTests.swift`

**Tests run.** See the #21 PR and `~/Obsidian/Personal/Hestia/Specs/2026-12-09-ha-device-tests.md`.

**Risks.**
- A banner during Night shows at Night's brightness and may be hard to read.
- The channel is only open while Hestia runs in the foreground: notifications sent
  while it is closed are lost (HA falls back to its push service, which Hestia
  doesn't use).

**Next action.** Owner check on the wall iPad (the #21 PR's steps); `reload` with #10.

**Follow-ups.** Wake the display for a banner if the owner wants it.

## To-do lists from Home Assistant (#37)

**Summary.** `HAToDoLink` (`HAToDoAPI.swift`) reads HA's `todo` entities over
the same `HAEntityClient` and WebSocket as the buttons: `todo/item/list`,
`todo/item/subscribe` (a live feed of a list's items) and the
`todo.update_item` action by item UID, to tick an item done (`completed`) or
open it again (`needs_action`). Parsing is all or nothing (uid, summary, a
known status, no repeated uid). `HAEntityClient`'s follow loop is now generic
(`HAFeed<Value>`, `HAEventReader`); `HAEntityFeed` is `HAFeed` of entity
states. HA refusing a subscription (a missing list) retries with backoff but
doesn't hold up taps and ticks. The app's `ToDoModel` keeps each followed
list's items, ticks optimistically and rolls back when HA refuses or the tick
doesn't reach it. Settings › Home Assistant › To-do Lists shows HA's lists and
a live, tickable view of each (the place to check it until the person page,
#38). Logs (`ha-todo`): counts, statuses and HA error codes only.

**Files changed.**
- HestiaKit: `HomeAssistant/HAToDoAPI.swift` (new), `HAEntityClient.swift`
  (generic follow), `HAEntityLink.swift` (`HAFeed`, `HAServiceCall.data`),
  `HAEntity.swift` (`HAEventReader`); tests `HAToDoTests.swift`, `FakeWebSocket.swift` (`all`)
- App: `Hestia/App/ToDoModel.swift`, `Hestia/Screens/ToDoListsSettings.swift`,
  `RootView.swift` (one link for buttons and to-dos), `SettingsSheet.swift`,
  `Log.swift` (`ha-todo`), `Localizable.xcstrings`; `HestiaTests/ToDoModelTests.swift`

**Tests run.** `./scripts/check.sh`; live check against the owner's HA in the #37 PR.

**Risks.**
- A tick HA confirmed stays shown until HA's next update of that list; an
  integration that never pushes updates would leave it shown as ticked even if
  HA changed it back meanwhile.
- No recurring chores: Local To-do has none (design note, open question 2).

**Live check (2026-12-14).** Passed on the wall iPad as `hestia-panel` with
`todo.shopping_list`: an item added in HA appeared, and a tick and an untick on
the panel reached HA (PR #42). `todo.family` is a CalDAV (iCloud) list, polled
by HA and frozen before the owner's Reminders upgrade, so it isn't usable.

**Next action.** The person page shows a member's list (#38); members' lists
must be Local To-do lists (not CalDAV/iCloud). Chores (#39).

**Follow-ups.** Per-person lists (Даша…) once the owner creates them in HA.

## Family members (#38)

**Summary.** A **family member** (`Family`, `FamilyMember` in
`HestiaKit/Sources/HestiaKit/Family/Family.swift`) has a name, a palette
colour, a picture (emoji or SF Symbol), calendars, a to-do list and a layout
(standard or big & simple). They live in `PanelSettings.family` with the
**shared calendars**; a damaged family decodes to none without touching the
other settings. Settings › Family (`FamilySettings.swift`) adds, edits,
reorders and removes members and picks the shared calendars, from HA's
calendars or the iPad's (`CalendarSources.choices()`). The Calendar screen
shows a chip per member beside the legend in every theme (`FamilyViews.swift`):
a tap filters to their calendars with shared ones faded
(`Family.events(_:for:)`, `CalendarEvent.isDimmed`), a second tap shows
everyone, and `FamilyFilter` ends with Active. A long press opens the person
page (`PersonPage`, `PersonAgenda`): their days and their to-do list
(`ToDoModel.follow`), standard or big & simple. A member's colour wins for
their HA calendars (`Family.calendarColors(over:)`); Settings › Calendars
shows those as "<name>'s colour". Logs: counts and on/off only, no names.

**Files changed.** HestiaKit: `Family/Family.swift` (new),
`Calendar/CalendarEvent.swift` (`isDimmed`), `Settings/PanelSettings.swift`;
tests `Family/FamilyTests.swift`, `PanelSettingsTests.swift`. App:
`Screens/FamilyViews.swift`, `FamilySettings.swift` (new),
`CalendarScreen.swift`, `Paper/PaperCalendar.swift`, `Dial/DialCalendar.swift`,
`Dial/DialScreens.swift`, `GlanceScreen.swift` (faded rows),
`CalendarColorsSection.swift`, `SettingsSheet.swift`, `ToDoListsSettings.swift`,
`App/ToDoModel.swift` (`statusMessage`), `CalendarSources.swift`,
`PanelSettingsModel.swift`, `Platform/EventKitCalendar.swift` (`calendars()`),
`RootView.swift`, `Localizable.xcstrings`; tests `ThemeSnapshotTests` (chips,
filters, person pages per theme), `CalendarSourcesTests`, `ToDoModelTests`.

**Tests run.** `./scripts/check.sh`; `scripts/l10n-missing.sh` prints nothing;
snapshots looked at in en and ru.

**Risks.** The chips' tap and long press share the Calendar's swipe area; a
long press that drifts may page instead. With the iPad's calendars (no HA),
a member's colour doesn't recolour their calendars (EventKit brings its own).
More chips than fit show pictures only, and the legend gives way to them.

**Next action.** Owner check on the wall iPad: Даша's chip and page (PR #38's steps).

**Follow-ups.** Chores with rewards (#39).

**Docs updated.** `CONTEXT.md` (Family member, Shared calendars, Settings),
this file, the vault design note.

## Settings as a Frame page (#56)

**Summary.** Settings is a full Frame page instead of the stock form, in every
theme. `Screens/SettingsFrame.swift` holds the pieces: `SettingsPage` (title,
Done or Back, thick rule), `SettingsSection` (caps head, card, note), the row
styles and Frame's button, switch, segments, menu and order arrows. A new area
is a section in its own file plus one line in `SettingsSheet`. It is a layer in
`RootView` beside the panel, not a sheet, so the touch observer stays in the
window; the panel's frame is flexible there, or a tall screen under the keyboard
pushes the page off the top. Family members and buttons reorder with arrows
(no drag or swipe to delete).

**Files changed.** `Screens/SettingsFrame.swift` (new), every Settings section
file, `RootView.swift`, `Localizable.xcstrings`,
`HestiaTests/SettingsSnapshotTests.swift` (new).

**Tests run.** `./scripts/check.sh`; `scripts/l10n-missing.sh` prints nothing;
snapshots looked at in en and ru; a pass through Settings in the simulator.

**Risks.** iOS 16 itself is unchecked: the keyboard over the page on the wall
iPad is the thing to look at.

**Next action.** Owner check on the wall iPad (steps in the PR).

**Follow-ups.** #51 and #52 add their Settings sections.

**Docs updated.** `CONTEXT.md` (Settings, Theme), this file, the vault design
note.

## Paper and Dial rail (#67)

**Summary.** `PanelRail` takes a `theme` and draws Frame's, `PaperRail` or
`DialRail`; `RailLayout` takes its rule from `rail.theme` (same 3 pt, so the
screens beside it don't move). The items live once in `PanelRail.places` /
`.settings`, the foot clock in `PanelRail.clock`. `RootView` passes the chosen
theme. Pattern for #68–#70: switch on `theme` in the shared view and put each
look in `Paper/` or `Dial/`, as `ThemedScreens` does.

**Files changed.** `Screens/PanelRail.swift`, `Screens/Paper/PaperRail.swift`,
`Screens/Dial/DialRail.swift` (new), `RootView.swift`,
`HestiaTests/ThemeSnapshotTests.swift` (the `rail-paper-*` and `rail-dial-*`
pictures now draw their own rail).

**Tests run.** `./scripts/check.sh`; rail snapshots looked at in en and ru.

**Risks.** None known; owner check on the wall iPad is open.

**Next action.** Owner check (steps in the PR), then #68 House.

**Follow-ups.** None.

**Docs updated.** This file.

## Countdown card (#52)

**Summary.** Settings › Countdowns (add, edit, remove: title, date, optional
emoji; `PanelSettings.countdowns`, kept across restarts) and a Countdown card
first in Home's right column. It shows the nearest countdown still to come:
COUNTDOWN, emoji and title, the date in grey, the days left big with a caps
DAYS (TODAY on the day). A tap shows the next, then wraps. No card when none is
left. Past countdowns hide by themselves and stay in Settings until removed.
Days are counted as calendar days (`CountdownDay` has no time zone).

**Files changed.** `HestiaKit/.../Countdown/Countdown.swift` (new) and its
tests, `PanelSettings.swift`, `Screens/CountdownCard.swift` and
`CountdownSettings.swift` (new), `GlanceScreen.swift` (`HomeCardColumn`),
`ThemedScreens.swift`, `RootView.swift`, `SettingsSheet.swift` (one line),
`PanelSettingsModel.swift` (log, counts only), `Localizable.xcstrings`
(DAYS is a plural entry; the card drops its number, the big figure shows it),
snapshots (`frame-glance-countdown*`, `settings-countdown*`).

**Tests run.** `./scripts/check.sh`; snapshots looked at in en and ru.

**Risks.** The date picker's graphical style is unchecked on iPadOS 16 on the
wall iPad. Titles are personal: only the count is logged.

**Next action.** Owner check on the wall iPad (steps in the PR).

**Follow-ups.** Paper and Dial have no Countdown card (Frame first).

**Docs updated.** `CONTEXT.md` (Home, Countdown), this file.

## People column (#51)

**Summary.** Home's top row ends with a People column: one row per family
member linked to a Home Assistant `person.*` (Settings › Family › a member ›
Home Assistant Person). `PersonPlace` (HestiaKit, `Family/People.swift`) reads
a person's state: `home` is Home, `not_home` Away, any other one-line state
the zone's name (cut at 32), and unknown, unavailable, missing or malformed a
dash. `PeopleModel` follows the linked persons over the shared
`HAEntityClient` (a `subscribe_entities` of its own on the same socket) from
`RootView`, keyed on the persons and the sign-in, not from Home: Home comes
back with every walk-by, and each new subscription after a refused token
would cost two failed logins. A refusal stops it until the sign-in changes.
It keeps the last places while the link retries, shows dashes once the link
has been down for 5 minutes (`lostAt`, compared with Home's minute clock),
and hides the column while signed out. Six to eight rows get a compact
layout. The log has counts by kind only. With
`-sample-home-assistant`, `SamplePeopleLink` stands in (Mum home, Dad at Work,
Mila at School, Grandma away).

**Files changed.** `HestiaKit/…/Family/People.swift` (new), `Family.swift`
(`FamilyMember.person`), `App/PeopleModel.swift` (new),
`Screens/PeopleColumn.swift` and `Screens/MemberPersonSection.swift` (new),
`GlanceScreen`, `HomeParts` (the weather's condition shrinks and cuts
instead of overflowing beside the column), `ThemedScreens`, `RootView`,
`SettingsSheet`,
`FamilySettings`, `SampleHomeAssistant`, `Log`, `Localizable.xcstrings`;
tests `PeopleTests`, `PeopleModelTests`, `PeopleSnapshotTests`, one more
Settings snapshot.

**Tests run.** `./scripts/check.sh`; `scripts/l10n-missing.sh`; snapshots
with 1, 3 and 5 people looked at in en and ru; in the simulator with
`-sample-home-assistant`, a member linked to `person.dad` in Settings showed
on Home as "Dad · Work" and the log had counts only.

**Risks.** Only Frame's Home has the column (Paper and Dial Home are #60).
Places stay as last sent for up to 5 minutes while the link retries; a
suspension the feed doesn't see (Hestia not in front) isn't counted. The
People feed keeps one WebSocket open while signed in. Beside the rail the weather
condition is cut ("PARTLY CL…") to make room for the column.

**Next action.** Owner check on the wall iPad with the real `person.*`
entities (steps in the PR).

**Docs updated.** `CONTEXT.md` (Home, Family member), this file, the vault
design note.

## Chores (#39)

On a big & simple person page the to-do list is chores: `ChoreProgress`
(HestiaKit `Family/`), a progress bar and a celebration (`FamilyViews.swift`;
still under Reduce Motion). The schedule line (item description) is never
parsed or shown (`HAToDoTests`). Reset is a Home Assistant automation, not
Hestia. Owner guide: `docs/chores.md`.

- Tests: `ChoreProgressTests`, `HAToDoTests`, person snapshots.
- Risks: celebration timing and look untried on the iPad; owner check with
  Даша's real list still open (`todo.dasha` is empty until the owner adds chores).
- **Next action:** owner adds chores to `todo.dasha` and checks the page on the wall iPad.

## Family on Home (#78)

**Summary.** Frame's Home has a **family strip** along its foot: one large
button per member (96 pt tall), linked to an HA person or not, so a member
without a `person.*` (Даша) shows too. #51's People column is gone; its places
show on the buttons (nothing when HA doesn't know). A big & simple member with
a list shows chores left ("2 left" and a number on the picture, or a tick),
counted only while the list is live. One tap opens the member's page over Home
(`DisplayModel.member`): from Active through the button, and from Glance
through `RootView`'s touch observer, which opens the member under the waking
touch (`MemberFrames`), because Active's screen replaces Glance's before a
button sees the touch end. The page closes with its ×, any rail item, HA's
wake on a screen, and when Active ends. `RootView` follows every member's
to-do list (`ToDoModel.follow(lists:)`, keyed on the lists and the sign-in);
the person page no longer follows its own. The big & simple page opens with
what's on now or next in words a child reads (`ChildWhen`: "in 25 minutes",
"in 2 hours" up to three hours, "today at 19:00", "tomorrow at 09:00"); the
bar, the ticks and the celebration take the member's colour; its × is 64 pt.
Settings › Family › member says chores with the bar need Big & simple when a
list is chosen on the standard page.

**Files changed.** `HestiaKit/…/Family/HomeFamily.swift` (new: `MemberTile`,
`Family.tiles`, `Family.toDoLists`, `ChildWhen`, `PersonAgenda.next`),
`Hestia/Screens/FamilyHome.swift` (new: `FamilyStrip`, `MemberButton`,
`MemberFrames`, `ChildNextCard`), `PeopleColumn.swift` removed,
`GlanceScreen`, `ThemedScreens`, `FamilyViews`, `FamilySettings`, `RootView`,
`DisplayModel`, `ToDoModel`, `TouchObserver` (reports the point),
`Localizable.xcstrings`, `CONTEXT.md`; tests `HomeFamilyTests`,
`DisplayModelTests`, `MemberFramesTests`, `ToDoModelTests`, snapshots (Home
with 0, 1, 4, 8 members, chores done, long names beside the rail, the child
page next and now, a Settings member with the hint); `PeopleSnapshotTests`
removed (its states moved to `ThemeSnapshotTests`).

**Tests run.** `./scripts/check.sh`; `scripts/l10n-missing.sh`; snapshots
looked at in en and ru; in the simulator (`-simulate-person`) one tap on a
member's button on Glance opened their page (log: `member page opened from
Home: bigAndSimple, chores on`).

**Risks.** The strip takes ~110 pt from Home's day list. A Glance touch on a
button opens the page from its touch-down, so a brush of a button opens it.
Chore counts and the pages hold one more subscription per member list for as
long as the panel is signed in. Paper and Dial Home have no strip yet (#80).

**Next action.** Owner check on the wall iPad (steps in the PR), then #80.

**Follow-ups.** #80 (Paper and Dial Home). The design note's "no marker on
today's hour bar for an event on another day" is not part of #78.

**Docs updated.** `CONTEXT.md` (Home, Family member), this file.

## Paper and Dial Home (#80)

**Summary.** Paper and Dial Home (Glance and Active's Today) now show the
family strip from #78, the next countdown and the next days, each drawn in the
theme: Paper with hairlines and serif, Dial with rings and pills.
`GlanceScreen(theme:)` feeds all three themes from the same live data, so the
member buttons report `MemberFrames` and one tap on Glance opens the page in
every theme. `CountdownCard` and `NextDaysCard` take a theme; `FamilyLook`
picks the button's shape. Paper lists cut to five rows a day, dropping
finished events first (`HomeLayout.trimmed`). Dial's Home timelines label a
bar with the title alone where room is short, or before the bar.

**Files changed.** `GlanceScreen`, `ThemedScreens`, `Paper/PaperScreens`,
`Dial/DialScreens`, `FamilyHome`, `FamilyViews`, `CountdownCard`,
`WeatherOnScreens`, `HomeLayout`, `Localizable.xcstrings` ("Countdown"),
`CONTEXT.md`; tests `ThemedHomeTests` (new: a button per member on screen, at
least 60 pt, 0/1/4/8 members, Glance and beside the rail),
`HomeLayoutTests`, `ThemeSnapshotTests` (Paper and Dial Home states).

**Tests run.** `./scripts/check.sh`; `scripts/l10n-missing.sh`; snapshots
looked at in en and ru.

**Risks.** Not yet seen on the wall iPad. Paper's Tomorrow list fades out
under a full Today. Dial's timelines are narrower beside the column.

**Next action.** Owner check on the wall iPad in Paper and Dial (steps in the
PR); #80 stays open until it passes.

**Follow-ups.** None new.

**Docs updated.** `CONTEXT.md` (Home, weather screen), this file.

## Overlapping events in the week grid (#86)

**Summary.** A week or 3-days column shares its width between overlapping
events only while each gets 72 pt (`WeekLayout.minimumBlockWidth`). Narrower,
the group is one stack (`WeekDay.items(width:)`, `WeekStack`): a row per event,
title first, "+N" when not all fit. A tap lists the group (`EventGroupCard`);
in Frame a row opens that event's card. Frame and Paper share this. Dial keeps
its lanes and adds more while one calendar's events overlap.

**Files changed.** `WeekLayout`, `DialLayout`; `Screens/WeekStack.swift` (new),
`CalendarScreen`, `Paper/PaperCalendar`; tests `CalendarLayoutTests`,
`DialLayoutTests`, `EventCardTests`, `ThemeSnapshotTests` (`*-overlaps`,
`*-stack-card`).

**Tests run.** `./scripts/check.sh`; `scripts/l10n-missing.sh`; snapshots
looked at in en and ru; stack, list and event card tapped in the simulator
with `-sample-calendar`.

**Risks.** A long chain of overlaps becomes one tall stack, which shows order
and start times but not each event's length.

**Next action.** None; no owner check.

**Follow-ups.** None new.

**Docs updated.** This file.
