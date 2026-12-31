# Handoff: current state

> The durable, committed pointer to where work stands. Agents read this at session
> start and update it at session end. Format: AGENTS.md → Handoff format.
> Replace the state; history is in git and the PRs, lasting facts in `CONTEXT.md`,
> `docs/adr/` and `docs/`.

## State (2026-12-31)

- Summary: v1 and the family, Frame Home and weather work are merged. The latest
  merges are `device.sh`'s screenshots and launch (#188), the test purge (#182)
  and the animated screensaver (#181). A code audit on 2026-12-30 found about 38
  bugs and code to delete; this trim of the docs is #184 and its fixes are #185
  (WebSocket and buttons), #187 (sign-in, push channel, dashboard) and #186
  (calendar, weather, family). Open issues: #1 (v1 PRD), #11 (wall-mount setup),
  #132 (text tests in Russian), #136 (main-thread monitoring), #143 (follow the
  room's light), #166 and #167 (weather and Home text fixes), #183 (Living sky
  redraws). Time together, schedule conflicts and the school walk's forecast are
  merged (#190); shared all-day entries no longer block Time together.
  The look of all three themes was gone over on the wall iPad itself
  (branch `fix/theme-polish`): Home's strip runs edge to edge and keeps the hours
  gone by, cards and rows use their room, and every page shares one margin, one
  face for controls and one ×.
- Files changed: in each PR.
- Tests run: in each PR; `./scripts/check.sh` is the local gate.
- Risks, not yet seen or measured on the wall iPad: the audit's fixes; the city
  on Dial's Home by day, at dusk and in snow (#179, seen only at night); how Time
  together reads from across the room, and whether counting shared
  plans with a time as busy hides real gaps; the screensaver's readability at wall
  distance and its power use over days; Paper's weather screens, fog and a real
  warning in force. `pymobiledevice3` doesn't name iPadOS 16 as tested: a later
  version could drop it, and `device.sh` then needs a tap on the icon again.
  GitHub cancels CI jobs that wait too long for a macOS runner, so check
  locally.
- Next action: the audit's second round, dead code, then the tests' repeated
  setup. The owner drags Dial's weather ring on the wall iPad (steps in
  #179; it was tried only in the simulator). #11 waits for the owner's restart test
  (`docs/setup-guide.md`, Part 6).
- Follow-ups:
  - Panel sensors disabled in Home Assistant are still sent: read `get_config`'s
    `entities`.
  - Launched before the iPad's first unlock, the sign-in recovers but commands and
    sensor reports can stay off until a restart: `HAPanelDevice` and
    `PanelDeviceInfo` still read a failing Keychain as empty.
  - `HAEntityClient`'s `tokenRejected` names no server: a late refusal can cost
    another server's token one renewal.
  - Day arithmetic drifts where clocks change at midnight (not Belgrade).
  - The hourly strip labels rain falling now with the dry forecast's chance.
- Docs updated: this file.
