# Handoff: current state

> The durable, committed pointer to where work stands. Agents read this at session
> start and update it at session end. Format: AGENTS.md → Handoff format.

## Summary

v1 design agreed (2026-12-08) and split into GitHub issues #1 (PRD) and #2–#11.
#3 added the project skeleton and the `cfgutil` device-testing loop.
#4 adds the display state machine (`HestiaKit/Sources/HestiaKit/DisplayState`),
the Ambient and Night clocks, placeholder Glance and Active screens, touch input
and per-state brightness. Presence is never "seen" until #7.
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
- WeatherKit capability not added yet; comes with #5.

## Next action

Sign in to the real HA on the wall iPad (#9 part 1 check), then #9 part 2
(mobile_app registration and sensors) and #18 (calendars from HA). Weather (#5)
needs the WeatherKit capability turned on for the app ID first.

## Follow-ups

- #7: with the camera denied, the spec wants Ambient ↔ Active only (no Glance).
- #8: touches on the system keyboard are in another window and don't restart the
  Active timeout.
- Optional: connect Xcode's MCP bridge (`xcrun mcpbridge`) to agent sessions.
- Frame fonts are system stand-ins (compressed SF, New York serif); bundling
  Archivo / Instrument Serif needs a follow-up issue.
- Debug launch arguments: `-sample-calendar` (fictional events) and
  `-simulate-person` (start in Glance); Release builds ignore them.
- A forgotten Settings PIN has no reset yet: the Keychain keeps it across
  reinstalls, so only erasing the iPad clears it. Needs a recovery path (#8).
- Write the repo's review profile, `docs/agents/pr-review.md`.

## Docs updated

- `CONTEXT.md` (night hours and timeout rules; family calendars from HA),
  ADR 0008 (supersedes the calendar part of ADR 0005), this handoff.
