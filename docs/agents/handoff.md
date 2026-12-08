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

Family calendars come from Home Assistant (ADR 0008, decided 2026-12-08): #18,
after the HA sign-in (#9). The iPad has no calendars of its own, so part 1 can
only show its empty state there. Next: #9 (HA sign-in), then #18; or #5
(weather), which needs the WeatherKit capability turned on for the app ID first.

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
