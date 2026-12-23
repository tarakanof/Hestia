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

By hand, after a change to Frame's layout or text.

Pictures, on the Mac:

1. In Terminal, go to the repo's folder.
2. Run `id=$(scripts/sim.sh up pictures)`.
3. Run `mkdir -p .device/pictures`.
4. Run `TEST_RUNNER_HESTIA_SNAPSHOT_DIR="$PWD/.device/pictures" xcodebuild test -project Hestia.xcodeproj -scheme Hestia -destination id=$id -testLanguage ru CODE_SIGNING_ALLOWED=NO`.
   Some older text tests compare English and fail under `ru` (#132); the
   pictures are still written.
5. Run `open .device/pictures`. Look at the `frame-` and `household-` pictures:
   no clipped or overlapping text.
6. Run `scripts/sim.sh down pictures`.

The wall iPad, plugged into the Mac by USB:

1. In Terminal, in the repo's folder, run `scripts/device.sh run`; wait for
   "Installed.".
2. Keep the log: `.device/logs/wall.log` if the log agent runs, else run
   `scripts/device.sh logs --out .device/logs/check.log` in a second window.
3. On the iPad, tap the **Hestia** icon.
4. Leave the panel until it shows the clock alone, then tap once. Home comes
   up; nothing else opens.
5. Tap the round menu button at the bottom right. The column of icons opens.
6. Tap **›** at its foot. It closes.
7. Swipe left starting at the right edge. It opens. Swipe right on it. It closes.
8. Drag the hours strip under the date slowly left until the date says
   **Tomorrow**. It follows the finger.
9. Flick the strip right, then left. It glides and stops; the list matches the
   date.
10. Tap a thin coloured bar. Its row lights up.
11. Tap **↩ Today** (or **Now**). The red line shows the time now.
12. From where you usually stand, read a lane's name, a forecast symbol and
    the Moon under the temperature.
13. Open **Settings › Accessibility › Motion**, turn **Reduce Motion** on,
    return to Hestia. The clouds in the header stand still. Turn it off again.
14. Open **Settings › Accessibility**, turn **VoiceOver** on, return to Hestia,
    touch a name, the date arrows and a plan. Each is read by name. Turn it off.
15. In the log, read the `first frame`, `loaded`, `stall` and `frames late` lines.
