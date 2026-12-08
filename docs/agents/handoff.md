# Handoff: current state

> The durable, committed pointer to where work stands. Agents read this at session
> start and update it at session end. Format: AGENTS.md → Handoff format.

## Summary

v1 design agreed (2026-12-08) and split into GitHub issues #1 (PRD) and #2–#11.
#3 added the project skeleton and the `cfgutil` device-testing loop.
#4 adds the display state machine (`HestiaKit/Sources/HestiaKit/DisplayState`),
the Ambient and Night clocks, placeholder Glance and Active screens, touch input
and per-state brightness. Presence is never "seen" until #7.

- Design spec: `~/Obsidian/Personal/Hestia/Specs/2026-12-08-hestia-v1-design.md`
- Decisions: `docs/adr/0002`–`0007`
- Device loop: `docs/testing/device-testing.md`

## Files changed (#4)

- `HestiaKit/Sources/HestiaKit/DisplayState/`, its tests
- `Hestia/RootView.swift`, `Hestia/App/`, `Hestia/Platform/`, `Hestia/Screens/`
- `HestiaTests/DisplayWiringTests.swift`

## Tests run

- `./scripts/check.sh`: HestiaKit and app tests green in the iPad (A16) simulator.
- Simulator: Ambient → tap → Active → Glance (2 min) → Ambient (2 more min).

## Risks

- Brightness levels are untried on hardware (the simulator ignores them).
- 2 GB RAM on the target iPad: web view + camera + SwiftUI; measure early (#7).
- Development-signed installs need the iPad's UDID registered in the developer
  portal.
- HA OAuth `client_id` needs a public page (GitHub Pages) with the redirect link (#9).
- WeatherKit capability not added yet; comes with #5.

## Next action

#5 (weather) or #6 (calendar). Mock-ups (#2) should happen before either is styled.

## Follow-ups

- #7: with the camera denied, the spec wants Ambient ↔ Active only (no Glance).
- #8: touches on the system keyboard are in another window and don't restart the
  Active timeout.
- Optional: connect Xcode's MCP bridge (`xcrun mcpbridge`) to agent sessions.
- Write the repo's review profile, `docs/agents/pr-review.md`.

## Docs updated

- `CONTEXT.md` (night hours and timeout rules), this handoff.
