# Regression Checklist

## Screensaver

`ThemeSnapshotTests.drawsScreensaver` renders Frame, Paper and Dial at
1024 × 768 with and without calendar and weather data, in evening rain, with
sun and Moon over the waterfront, and on a wider iPad with stale weather. Inspect the rendered images for clipped clock digits,
low contrast against the sky, text covering the waterfront and a missing age on stale readings.

`HeaderSceneryTests` checks that each theme's screensaver moves in All
and Calm, pauses when covered or set to Still, and respects Reduce Motion
and Low Power Mode. Night keeps its dim clock.

`HolidayTests` covers the local midnight rollover and overlapping dates.
`HolidayArtTests` checks the bundled layers and compares Ambient with and
without a birthday on the same day. With `TEST_RUNNER_HESTIA_SNAPSHOT_DIR`
set, the three `holiday-<theme>` images show the cake below the clock or ring.
The cake and candles should both be visible, with no change to the next event.
Each illustration uses a transparent 480 × 300 PNG at 2×. A moving detail
shares its base picture’s canvas and uses the suffix `-detail`.

## Home countdown

`CountdownTests` checks whole-name holiday matching, including a household
date different from the public holiday and an explicit emoji. `HolidayArtTests`
renders a New Year countdown beside the number in all three themes. Its
`countdown-small` pictures show the same illustration in the compact row.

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
| Time together, shared plans, stale coverage, school walk, overlaps and forecast | `SchoolAgendaTests.swift`, `SchoolHomeTests`, `FamilyTimeTests` |
| Friday to Monday, next school day, school week | `HouseholdTests`, `SchoolHomeTests`, `HomeScaleTests` |
| Lanes and household lane | `HomeLaneTests`, `HomeScaleTests` |
| Chore tick, rollback, recurrence | `HouseholdTests`, `HomeChoresTests`, `ToDoModelTests` |
| Weather screen (Day line, Living sky, Columns, the choice in Settings), the night hours' Moon | `WeatherTimelineTests`, `WeatherPeriodTests`, `DayLineTests`, `WeatherColumnsTests`, `HouseholdTests`, `MoonTests`, `WeatherModelTests` |
| Living sky: handle and ring, the pointer and its time, the river, the day's play, gust, readable words, pictures kept and let go | `LivingSkyTests` (HestiaKit and app), `ThemeSnapshotTests`, `WarningViewsTests` |
| The Moon in the sky, the wind's way, the windsock and what a tap says | `MoonPositionTests`, `HeaderSceneTests`, `WindsockTests`, `SkySignTests`, `HeaderSceneryTests` |
| Official warnings: reading, updates and cancellations, no answer, expiry; strip, sheet, signs, Settings | `MeteoAlarmTests`, `WeatherWarningTests`, `WarningsModelTests`, `MeteoAlarmFetchTests`, `WarningViewsTests`, `SettingsSnapshotTests` |
| Lightning and its flash, hail, sleet, fog's banks | `HeaderSceneTests`, `WeatherStrikesTests`, `HeaderSceneryTests`, `DayLineTests` |
| Trees, smoke, leaves, petals, lying snow, past hours, Effects | `LandscapeTests`, `SeasonTests`, `WeatherModelTests`, `ThemeSnapshotTests` |
| The Belgrade Waterfront in the city: clear of the clock, the weather, trees and smoke | `SeasonTests`, `HeaderSceneryTests`, `PaperHomeSceneTests`, `ThemeSnapshotTests` |
| Dial's Home sky: words readable, nothing below the header, the city after dark, warning sign | `DialHomeSkyTests` |
| Paper's Home: the engraved scene, as strong behind the words as beside them, the river over the date, the sun clear of the people | `PaperHomeSceneTests`, `ThemeSnapshotTests` |
| Settings lock | `SettingsLockTests`, `SettingsIdleTests`, `PinChangeTests` |
| Seven rows at 1024 × 768 and 1194 × 834, menu shut and open | `HouseholdTests`, `HomePageTests` |
| The strip from edge to edge, few rows taller, no hole among the people, the Day line to its card's edges (Paper's to the screen's, over the river and clear of the city), the week over New Year | `HomeScaleTests`, `HomePageTests`, `ThemedHomeTests`, `DayLineTests`, `CalendarTitleTests` |
| Every button named for VoiceOver | `HouseholdTests` |
| Paper and Dial have Frame's layout on Home, the rail and the Calendar, each in its own look | `ThemeSnapshotTests` (`rail-paper-*`, `rail-dial-*`), `ThemedHomeTests`, `CalendarHeaderTests` |

By hand, after a change to Frame's layout or text. VoiceOver and Reduce Motion
are not checked by hand (the owner's choice for a home project).

Pictures, on the Mac:

1. In Terminal, go to the repo's folder.
2. Run `id=$(scripts/sim.sh up pictures)`.
3. Run `mkdir -p .device/pictures`.
4. Run `TEST_RUNNER_HESTIA_SNAPSHOT_DIR="$PWD/.device/pictures" xcodebuild test -project Hestia.xcodeproj -scheme Hestia -destination id=$id -testLanguage ru CODE_SIGNING_ALLOWED=NO`.
   Some older text tests compare English and fail under `ru` (#132); the
   pictures are still written.
   Only this variable makes the tests write pictures, draw them at 2x and run
   the `aSheet…` tests, which check nothing by themselves.
5. Run `open .device/pictures`. Look at the `frame-` and `household-` pictures:
   no clipped or overlapping text.
6. Run `scripts/sim.sh down pictures`.

The wall iPad, plugged into the Mac by USB:

1. Keep the log: `.device/logs/wall.log` if the log agent runs, else run
   `scripts/device.sh logs --out .device/logs/check.log` in Terminal, in the
   repo's folder, and leave it running.
2. In a second window, run `scripts/device.sh run`; wait for "Installed.".
3. Hestia comes up by itself. If the command says "Not launched", swipe Hestia
   away, wait ten seconds and tap its icon.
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

## Weather on the wall iPad (#145)

Keep the log (`.device/logs/wall.log` if the log agent runs, else
`scripts/device.sh logs --out .device/logs/weather.log`). Then install the new
build: on the Mac, run `scripts/device.sh run` and wait for "Installed.". The
labels are the English ones (**Settings › General › Language**).

1. Hestia comes up by itself. If the command says "Not launched", swipe Hestia
   away, wait ten seconds and tap its icon.
2. Tap the screen.
3. If there is a round menu button at the bottom right, tap it.
4. Tap the sliders icon.
5. Enter the Settings PIN.
6. Tap **Screen**.
7. Scroll down and set **Theme** to **Frame** (second run: **Paper**; third: **Dial**).
8. Tap **Weather**.
9. Set **Effects** to **All**. Log: `weather effects all`, unless it was All.
10. Set **Warnings** to **All levels**. Log: `warnings all, …`, unless it was All
    levels.
11. Set **Area** to your own. Log: `warnings all, an area`, then `warnings read:`.
    If it was set already, take the last `warnings read:` line instead (at most
    20 minutes old).
12. Set **Weather screen** to **Day line**. Log: `weather screen dayLine`, unless
    it was Day line.
13. Tap **Done**.
14. Tap the temperature. The temperature line opens with precipitation
    bars for wet hours and a row of wind speeds when available. Log: `screen weather`.
15. Drag the handle on the line to the right. The highlighted time, reading and sky follow together.
16. Tap the **Tomorrow** card. Log: `weather day 1`.
17. Tap **×**. Home is back. Log: `screen today`.
18. Tap the sliders icon.
19. Enter the PIN.
20. Tap **Weather**.
21. Set **Weather screen** to **Columns**. Log: `weather screen columns`.
22. Tap **Done**.
23. Tap the temperature. Six days show as columns.
24. Tap the **Tomorrow** column. It opens. Log: `weather day 1`.
25. Tap **Morning**. Its hours show. Log: `weather part open`.
26. Tap **×**.
27. Tap the sliders icon.
28. Enter the PIN.
29. Tap **Weather**.
30. Set **Weather screen** to **Living sky**. Log: `weather screen livingSky`.
31. Tap **Done**.
32. Tap the temperature. The sky opens. Log: `weather sky …`.
33. Drag the sun or the Moon (a plain knob when neither is up) to the right. In
    **Dial**, drag the point round the ring to the left and to the right, more
    than once round: it stays under the finger, but skips the part of this hour that has passed. There is no dotted or ruled line in
    the sky; the sun and the Moon go behind the city at the horizon; in **Frame**
    and **Paper** the river shows between the city and the graph, and a dot on
    the temperature line moves with them. A line goes down from the dot to the
    time in a dark capsule over the hours, whole at both ends; the line at the
    top says only **Now**, **Today** or the day.
    Drag a finger along the graph under the city: the time follows it too. Under
    the line, rainy hours have bars with figures, and a dry day says
    **No rain or snow**. In **Dial**, rain and snow arcs carry a figure.
34. Tap **24 hours**. The button says **Stop**. Log: `weather sky plays the day`.
35. Tap the sky. It stops. Log: `weather sky stopped`.
36. Draw a finger left across the empty sky (**Dial**: below the ring). Log:
    `weather sky gust to the left`.
37. Tap **Tomorrow** on the right. Log: `weather day 1`.
38. Tap **×**.
39. Do steps 4–38 again with **Paper** at step 7, then again with **Dial**.
40. Tap the sliders icon.
41. Enter the PIN.
42. Tap **Weather**.
43. Set **Weather screen** back to what you use.
44. Set **Effects** back to what you use.
45. Tap **Screen**.
46. Scroll down and set **Theme** back to what you use.
47. Tap **Done**.

Afterwards, in the log since step 1,
`grep -E "stall|frames late|memory|thermal"`: no `stall` while dragging, and
note the `memory` of the last `frames late` line.

A warning's triangle and strip show only while the weather service has one for
the area: then tap the strip (`weather warnings opened: …`) and read the sheet.

## Camera and lock on the wall iPad (#135)

1. In Terminal, in the repo's folder, run `scripts/device.sh run`; wait for
   "Installed.".
2. Hestia comes up by itself. If the command says "Not launched", swipe Hestia
   away, wait ten seconds and tap its icon.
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
