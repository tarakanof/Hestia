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
| Weather screen (Day line, Living sky, Columns, the choice in Settings), the night hours' Moon | `WeatherTimelineTests`, `WeatherPeriodTests`, `DayLineTests`, `WeatherColumnsTests`, `HouseholdTests`, `MoonTests`, `WeatherModelTests` |
| Living sky: handle and ring, the day's play, gust, readable words, pictures kept and let go | `LivingSkyTests` (HestiaKit and app), `ThemeSnapshotTests`, `WarningViewsTests` |
| The Moon in the sky, the wind's way, the windsock and what a tap says | `MoonPositionTests`, `HeaderSceneTests`, `WindsockTests`, `SkySignTests`, `HeaderSceneryTests` |
| Official warnings: reading, updates and cancellations, no answer, expiry; strip, sheet, signs, Settings | `MeteoAlarmTests`, `WeatherWarningTests`, `WarningsModelTests`, `MeteoAlarmFetchTests`, `WarningViewsTests`, `SettingsSnapshotTests` |
| Lightning and its flash, hail, sleet, fog's banks | `HeaderSceneTests`, `WeatherStrikesTests`, `HeaderSceneryTests`, `DayLineTests` |
| Trees, smoke, leaves, petals, lying snow, past hours, Effects | `LandscapeTests`, `SeasonTests`, `WeatherModelTests`, `ThemeSnapshotTests` |
| Dial's Home sky: words readable, nothing over the timelines, no ground, warning sign | `DialHomeSkyTests` |
| Paper's Home: the engraved scene, clear paper behind the words, Today and Tomorrow still fit | `PaperHomeSceneTests`, `ThemeSnapshotTests` |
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
   **Tomorrow**, without lifting the finger. The strip and the date move; the
   list stays. Lift it: the list changes to the date's day.
9. Flick the strip right, then left. It glides without stutter; when it stops,
   the list matches the date. On every day, today too, the list has that day's
   events only. Flick again and, while it still glides, tap the
   round menu button: the strip stops, and the list matches the date.
10. Tap a thin coloured bar. Its row lights up.
11. Tap **↩ Today** (or **Now**). The red line shows the time now.
12. From where you usually stand, read a lane's name, a forecast symbol and
    a small Moon at a night hour of the forecast.
13. In the log, read the `first frame`, `loaded`, `stall` and `frames late` lines.

## Camera and lock on the wall iPad (#135)

1. In Terminal, in the repo's folder, run `scripts/device.sh run`; wait for
   "Installed.".
2. On the iPad, tap the **Hestia** icon.
3. Open **Settings**, tap **Screen** and set **Screensaver after** to
   **30 seconds**. Tap **Done**.
4. Stand out of the camera's sight. Within a minute the panel shows the clock
   alone. The log says `camera looking`.
5. Stand in front of the panel. Home comes up. The log says `camera stopped`,
   and no `frame` lines follow. Stay where you are.
6. Without touching, wait 30 s. The clock comes back, then, as you are still
   there, Home again.
7. Tap Home, then keep tapping every 10 s for a minute. It stays.
8. In Home Assistant, the panel's **Presence** stays on all through 5–7.
9. In **Settings › Screen**, set **Screensaver after** back to **15 minutes**.
