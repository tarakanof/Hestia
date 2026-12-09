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

## Settings (#8 part 1)

Settings gets Brightness (a slider per display state, previewed live), Night
hours and Timeouts, kept in `PanelSettings` (HestiaKit, UserDefaults key
`panel.settings`) and applied at once through `DisplayModel.apply` and
`PanelSettingsModel.brightness(for:)`. Settings PIN › Change PIN (current PIN,
then the new one twice). Forgotten PIN: deleting and reinstalling Hestia clears
it (`PinRecovery`, a Keychain install mark; decision in the vault, `2026-12-09-settings-design.md`).
Areas add their Settings section as one line in `SettingsSheet`'s `Form`, with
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

## Themes (#14 part 1)

Settings › Theme switches between Frame (default), Paper and Dial at once
(`PanelSettings.theme`, `Theme` in HestiaKit). Ambient, Glance (and Active's
Today) and Night have a view per theme (`Hestia/Screens/Paper/`, `Dial/`,
`ThemedScreens.swift`); Dial's ring and timelines come from `DialLayout` in
HestiaKit. `ThemeSnapshotTests` draws each at 1024 × 768
(`TEST_RUNNER_HESTIA_SNAPSHOT_DIR=<folder>` keeps the pictures).

- Follow-ups: Paper and Dial views for the Calendar (Agenda / Week / Month)
  and Weather screens once those land; weather on Paper / Dial Ambient and
  Glance (#5); the button bar is still Frame-styled in every theme.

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

## Tests run

- #6: `./scripts/check.sh` green (54 HestiaKit, 13 app tests). Simulator: the
  calendar prompt, the empty state, sample data (`-sample-calendar
  -simulate-person`), and an event added in the Calendar app appearing in Hestia
  without a relaunch.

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
- Write the repo's review profile, `docs/agents/pr-review.md`.

## Docs updated

- `CONTEXT.md` (night hours and timeout rules; family calendars from HA),
  ADR 0008 (supersedes the calendar part of ADR 0005), this handoff.
