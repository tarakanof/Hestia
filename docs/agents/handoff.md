# Handoff: current state

> The durable, committed pointer to where work stands. Agents read this at session
> start and update it at session end. Format: AGENTS.md → Handoff format.
> Replace the state; history is in git and the PRs, lasting facts in `CONTEXT.md`,
> `docs/adr/` and `docs/`.

## State (2026-12-30)

- Summary: v1 and the family, Frame Home and weather work are merged. The latest
  merges are the test purge (#182), the animated Belgrade screensaver in all
  three themes (#181), the app icon (#180) and Day line's single time axis
  (#178). Open issues: #1 (v1 PRD), #11 (wall-mount setup), #132 (text tests in
  Russian), #136 (main-thread monitoring), #143 (follow the room's light), #166
  and #167 (weather and Home text fixes), #183 (Living sky redraws).
- Files changed: none since the merges above.
- Tests run: in each PR; `./scripts/check.sh` is the local gate.
- Risks, not yet seen or measured on the wall iPad: the screensaver's readability
  at wall distance and its power use over days; Paper's weather screens, fog and
  a real warning in force. GitHub cancels CI jobs that wait too long for a macOS
  runner, so check locally.
- Next action: #179 (Belgrade on Dial's Home) is open and conflicts with `main`:
  bring it up to date and review it. #11 waits for the owner's restart test
  (`docs/setup-guide.md`, Part 6).
- Follow-ups: HestiaKit code that only its tests use (`DialLayout`'s timeline
  parts, `Agenda.columns` and `shown`, `HomeLayout.trimmed`,
  `SharedInPersonalView.dimmed`). Panel sensors disabled in Home Assistant are
  still sent: read `get_config`'s `entities`.
- Docs updated: this file.
