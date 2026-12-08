# Handoff: current state

> The durable, committed pointer to where work stands. Agents read this at session
> start and update it at session end. Format: AGENTS.md → Handoff format.

## Summary

v1 design agreed (2026-12-08) and split into GitHub issues #1 (PRD) and #2–#11.
#3 adds the Xcode project (synced folders, iPadOS 16, iPad only, landscape), the
local `HestiaKit` package, Swift Testing tests, and the device-testing workflow
over Apple Configurator's `cfgutil` (the iPad on iOS 16 can't be debugged by
Xcode 27).

- Design spec: `~/Obsidian/Personal/Hestia/Specs/2026-12-08-hestia-v1-design.md`
- Decisions: `docs/adr/0002`–`0007`
- Device loop: `docs/testing/device-testing.md`

## Files changed (#3)

- `Hestia.xcodeproj`, `Hestia/`, `HestiaTests/`, `HestiaKit/`, `Config/`
- `scripts/check.sh` (from the bootstrap), `.gitignore`

## Tests run

- `./scripts/check.sh`: HestiaKit and app tests green in the iPad (A16) simulator.
- Signed `xcodebuild archive` for `generic/platform=iOS` succeeds.

## Risks

- 2 GB RAM on the target iPad: web view + camera + SwiftUI; measure early (#7).
- Development-signed installs need the iPad's UDID registered in the developer
  portal.
- HA OAuth `client_id` needs a public page (GitHub Pages) with the redirect link (#9).
- WeatherKit capability not added yet; comes with #5.

## Next action

#4: display state machine in HestiaKit + Ambient clock. Mock-ups (#2) should
happen before #4–#6 are styled.

## Follow-ups

- Optional: connect Xcode's MCP bridge (`xcrun mcpbridge`) to agent sessions.
- Write the repo's review profile, `docs/agents/pr-review.md`.

## Docs updated

- ADR 0003 (device loop), ADR 0007 (XcodeGen used once, xcconfig signing),
  `docs/testing/device-testing.md`, `README.md`.
