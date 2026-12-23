# Regression Checklist

## Before merge

- [ ] `./scripts/check.sh` passes.
- [ ] Changed behavior has tests (behavior via public interface, not internals).
- [ ] Existing critical flows still work.
- [ ] Error, loading, and empty states still work where relevant.
- [ ] Secrets and credentials are not logged.
- [ ] Public behavior changes are documented.
- [ ] `docs/agents/handoff.md` and the tracker are updated.

## Frame Home (#104)

`./scripts/check.sh` runs these. `HouseholdTests` walks the whole page over the
made-up household in `FakeHousehold` (fixed Friday before a shift change, a
shared calendar, two plans at once, chores that recur, a calendar read that can
fail, a seven-hour forecast).

| What | Tests |
| --- | --- |
| Cold launch with kept and with missing calendars, a missed refresh | `HouseholdTests`, `CalendarModelTests`, `FileCalendarKeepTests` |
| Waking touch, one-tap person, Everyone, Today, inactivity reset | `HouseholdTests`, `DisplayWiringTests`, `ReadingContextTests` |
| Menu shut and open, edge swipe, routes to Calendar, House, Settings | `RailTests` (app and HestiaKit), `HouseholdTests` |
| Friday to Monday, next school day, school week | `HouseholdTests`, `SchoolHomeTests`, `HomeScaleTests` |
| Lanes and household lane | `HomeLaneTests`, `HomeScaleTests` |
| Chore tick, rollback, recurrence | `HouseholdTests`, `HomeChoresTests`, `ToDoModelTests` |
| Weather and Moon windows | `HouseholdTests`, `MoonTests`, `WeatherModelTests` |
| Settings lock | `SettingsLockTests`, `SettingsIdleTests`, `PinChangeTests` |
| Seven rows at 1024 × 768 and 1194 × 834, menu shut and open | `HouseholdTests`, `HomePageTests` |
| Every button named for VoiceOver | `HouseholdTests` |
| Paper and Dial | `ThemeSnapshotTests`, `ThemedHomeTests` |

By hand, after a change to Frame's layout or text:

- [ ] Russian and English pictures. Write them to a folder and look at them:
      `TEST_RUNNER_HESTIA_SNAPSHOT_DIR=<folder> xcodebuild test … -testLanguage ru`.
      Some older text tests compare English and fail under `ru`.
- [ ] Under Reduce Motion a new animation fades or doesn't move.
- [ ] On the wall iPad (`docs/testing/device-testing.md`): first touch from
      Ambient, the edge swipe and the menu button, a long drag and a fling of
      the time scale across midnight, a tap on a thin bar, the header's motion,
      legibility from across the room, VoiceOver, Reduce Motion, and the log's
      `first frame`, `loaded`, `stall` and `frames late` lines.
