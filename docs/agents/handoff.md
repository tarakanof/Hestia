# Handoff: current state

> The durable, committed pointer to where work stands. Agents read this at session
> start and update it at session end. Format: AGENTS.md → Handoff format.
> Replace the state; history is in git and the PRs, lasting facts in `CONTEXT.md`,
> `docs/adr/` and `docs/`.

## Faster Ambient presence (2026-12-31)

- Summary — Ambient waits one second after each camera check. Night still
  waits three seconds when enabled. Dark frames still extend the wait to ten.
- Files changed — PresencePolicy, PresencePolicyTests and PresenceMonitorTests.
- Tests run — scripts/check.sh passed with 950 package and 588 app tests.
  Local review found no issues. Installed a0a33d1 on the wall iPad. Its first
  ten-minute summary recorded 314 samples, two ignored, zero failures, zero
  stalls, 50 MB memory and nominal thermal state.
- Risks — Long-term power use and comparative detection rate remain unmeasured.
- Next action — Integrate fix/faster-ambient-presence before the next release.
- Follow-ups — Keep the normal ten-minute summaries for longer comparisons.
- Docs updated — CONTEXT.md, device-testing.md, presence design and this handoff.

## Holiday artwork (2026-12-31)

- Summary — Ambient follows the local holiday calendar. Home countdowns use
  recognized titles unless the owner supplied an emoji. All three themes have
  transparent illustrations. Night stays unchanged.
- Files changed — Holiday, CalendarEvent, EventKitCalendar, Countdown,
  AmbientScreen, CountdownCard, HolidayPicture, HolidayArt and their tests.
- Tests run — 950 package tests passed. HolidayArtTests passed for all themes.
  On the wall iPad running iPadOS 16.7.16, Paper showed the tree beside the
  bridge with the skyline visible. The owner approved the larger Home card
  after the 17:18 install. Compact countdown renders were unchanged.
- Risks — Frame and Dial have simulator coverage only for this change.
- Next action — review the holiday branch before merging.
- Follow-ups — check the tree-to-fireworks transition on the panel when
  Ambient next appears on New Year's Day. Local midnight is covered in tests.
- Docs updated — CONTEXT.md and docs/testing/regression-checklist.md.

## State (2026-12-31)

- Summary: v1 and the family, Frame Home and weather work are merged. The code
  audit of 2026-12-30 is finished: bug fixes (#185, #186, #187), dead code
  (#191, #193), repeated logic (#195, #196), tests (#198) and six screen bugs
  (#197). The look of all three themes was gone over on the wall iPad itself
  (#199): Home's strip runs edge to edge and keeps the hours gone by, cards and
  rows use their room, and every page shares one margin, one face for controls
  and one ×. #202 stops a lesson's name being cut. Paper's scene is drawn the
  moment the theme is chosen, with nothing pale behind the words; its Home shows
  a strip of river, and Day line the river down to the near bank
  (`fix/paper-header-after-switch`). The wall iPad runs the holiday build described above. Open
  issues: #1 (v1 PRD), #11 (wall-mount setup), #132 (text tests in Russian),
  #136 (main-thread monitoring), #143 (follow the room's light), #166 and #167
  (weather and Home text fixes), #183 (Living sky redraws).
- Files changed: in each PR.
- Tests run: `./scripts/check.sh` on the content of `9f5b493`: 945 package and
  575 app tests passed. It is the only gate: the GitHub workflows are disabled
  since 2026-12-31 (`gh workflow enable CI` turns CI back on).
- Risks, not yet seen or measured on the wall iPad: the audit's fixes and #197's
  screens, where a weather handle stuck by an interrupted touch was tried only in
  the iOS 27 simulator; the city on Dial's Home by day, at dusk and in snow (#179,
  seen only at night); how Time together reads from across the room, and whether
  counting shared plans with a time as busy hides real gaps; the screensaver's
  readability at wall distance and its power use over days; Paper's weather
  screens, fog and a real warning in force. `pymobiledevice3` doesn't name
  iPadOS 16 as tested: a later version could drop it, and `device.sh` then needs a
  tap on the icon again.
- Next action: the owner drags Dial's weather ring on the wall iPad (steps in
  #179; it was tried only in the simulator). #11 waits for the owner's restart
  test (`docs/setup-guide.md`, Part 6).
- Follow-ups:
  - Paper's screensaver clock had its last figure cut off at the right edge once
    (an 8, seen 2026-12-31 at 11:58).
  - Frame's Day line still fades its sky behind the words: its dark text needs it
    at night.
  - `WeatherColumnsTests.aTapDrawsNoOtherColumnAndEachSkyOnce` failed once on a
    busy Mac.
  - No test notices when `HAEntityClient` forgets to mark a failed subscription
    down, and none cancels a touch.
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
