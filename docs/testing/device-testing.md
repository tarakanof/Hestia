# Testing on the real iPad

The target iPad (5th generation, iPadOS 16.7) can't be debugged by Xcode 27,
which supports on-device debugging only for iOS 17 and later. Apple's
Configurator tools still work with it, so the loop on the device is
**build → install → launch → read the log**, all from `scripts/device.sh`.

## One-time setup

iPadOS 16 runs a build signed for registered devices (development or ad hoc)
only with **Settings → Privacy & Security → Developer Mode** on. An erase turns
it off, and while it is off Single App Mode keeps retrying the launch and the
screen stays black (the log shows `Developer mode is required to run this
application`). It can only be switched on at the iPad.

For the rest, follow the [setup guide](../setup-guide.md)'s Parts 1, 3 and 4.
Skip Part 2: it erases the iPad, and testing needs no supervision. When the iPad
is first connected by USB, tap **Trust** on it. For `launch` and `screenshot`,
also run `uv tool install --managed-python pymobiledevice3` on the Mac (GPL 3.0; a
tool beside the project, never part of the app).

## The script

`scripts/device.sh` wraps Apple Configurator's `cfgutil` (inside the app, at
`/Applications/Apple Configurator.app/Contents/MacOS/cfgutil`) and macOS's `log`
tool. Builds and pulled logs go to `.device/` (git-ignored).

```bash
scripts/device.sh run                  # build an ad hoc IPA, install and launch it
scripts/device.sh launch               # start Hestia, stopping a running copy first
scripts/device.sh screenshot [FILE]    # PNG of the iPad's screen in .device/screens/; prints its path
scripts/device.sh logs                 # stream Hestia's messages; Ctrl-C stops
scripts/device.sh logs --out FILE      # same, appended to FILE (agents run this in the background)
scripts/device.sh logs --system        # every line naming Hestia (UIKit, SpringBoard, RunningBoard)
scripts/device.sh logs --all           # the whole device log, unfiltered
scripts/device.sh collect --last 30m   # stored log archive, incl. lines from before you connected (sudo)
scripts/device.sh info                 # iPadOS version, battery, charging, supervised
```

- `logs` needs no password. By default it keeps Hestia's own messages
  (`Hestia[pid] <Notice>: …`) and the system's lines about it ending:
  RunningBoard terminations, memory (jetsam) kills, crash reports by
  `ReportCrash`/`osanalyticshelper`. `--system` adds everything else that names
  Hestia (about a line a second while it is in front); `--all` is unfiltered.
- `collect` runs `log collect --device-udid`, which macOS allows only as root.
  An agent asks the owner for the password with a secret prompt and passes it
  as a file in `HESTIA_SUDO_PASSWORD_FILE`.
- The iPad holds an install back for as long as the old copy of Hestia runs,
  though `cfgutil` has reported it done. With `pymobiledevice3`, `install` stops
  Hestia, waits for the new copy and fails if it doesn't come; `run` then
  launches it, and after `install` alone you run `launch`. Without it, someone
  swipes Hestia away, waits ten seconds and taps the icon. While Hestia is closed
  the screen keeps iPadOS's own brightness.
- Keep Single App Mode off while developing: on 2026-12-08 Hestia
  did not come back under it after a reinstall or a restart, and removing it
  left the screen frozen until `cfgutil restart` (details in #11).
- `install`, `launch` and `screenshot` load Apple's developer disk image first,
  downloading it once. The iPad drops it on every restart.
- Screenshots can show the family's calendar: keep them in `.device/`. They don't
  show how bright the screen is; the `brightness` log lines do.
- Nothing here taps or swipes on the iPad: do that in the simulator.

## What the app logs

Hestia logs with `os.Logger` (`Hestia/Platform/Log.swift`), subsystem
`io.github.tarakanof.hestia`, one category per area (`app`, `display`, …).

- Log at `.notice` (or `.error`/`.fault`) whatever an agent needs to see on the
  device: the system stores those. `.info` is kept only briefly and `.debug` not
  at all ([Apple: Generating log messages from your code](https://developer.apple.com/documentation/os/generating-log-messages-from-your-code)).
- Interpolated values are redacted (`<private>`) unless marked
  `privacy: .public`. What may be public, and what is never logged:
  [AGENTS.md](../../AGENTS.md), Security.
- Frame's rail (#106) logs `menu opened` and `menu closed`, and `menu swipe`
  after one that a swipe did (not the button or Hide). Its school week (#109)
  logs `school week opened` and `school week closed`. Its time scale (#112)
  logs `time scale shown` and `time scale hidden`, and `time scale on day N`
  when it comes to another day (N days from today, no plans).
- Messages today, as seen on the iPad:

  ```
  Hestia[472] <Notice>: launch version 0.1.0 (1) on Version 16.7.16 (Build 20H392)
  Hestia[472] <Notice>: scene active
  Hestia[472] <Notice>: brightness 0.25
  Hestia[472] <Notice>: state ambient -> active on touch
  Hestia[472] <Notice>: brightness 0.80
  ```

- Speed (#98), category `perf`. A frame 0.25 s or more late is a stall,
  logged at once with the screen (or `settings`, `member`) and display state
  it happened on. Every ten minutes a summary counts the frames 0.05 s or
  more late, by place, with memory. Frames are timed at 60 a second while
  Active and 4 a second otherwise, where only stalls count. The first frame
  is timed from the app's start (iPadOS may start the process long before).
  Calendar and weather loads log their time.

  ```
  Hestia[472] <Notice>: first frame 0.61 s after app start
  Hestia[472] <Notice>: stall 0.42 s on calendar active
  Hestia[472] <Notice>: frames late 12 (today active 8, calendar active 4), longest 0.42 s, stalls 1, memory 71 MB
  Hestia[472] <Notice>: loaded 14 events in 0.84 s
  ```

  Read a day of it with `grep -E "stall|frames late|first frame| in [0-9.]+ s" .device/logs/wall.log`.

- Settings (ADR 0009) log `settings area family` and `settings page member` (the
  kind of page, never whose) as they open, so a `stall … on settings` says which
  page it was. `grep -E "settings|stall" .device/logs/wall.log`.

- Header scene (#115): what Frame's header shows (the light, clouds from 0 to 4,
  the Moon, what falls, fog, wind, `to the left` in a westerly) and whether it moves, on every change; and each time
  it draws new pictures, how long that took, off the main thread. It should say
  `still` as soon as something covers Home, and draw nothing while the weather
  and the light stay. More `stall` or `frames late` on `today` than before this
  scene is its cost: compare with Reduce Motion on, which keeps it still.

  ```
  Hestia[472] <Notice>: header day, clouds 2 of 4, moving
  Hestia[472] <Notice>: header drew 5 pictures in 0.11 s
  ```

- Weather screen (#146): its sky logs the same lines as `weather sky`, and a day
  card tapped logs `weather day 0` to `5`. Dragging back over hours already seen
  should draw no new pictures; `stall … on weather` or many `frames late` on
  `weather` mean the drag is not smooth. Paper and Dial draw their own sky
  (#147): check the same lines in each theme.
  `grep -E "weather|stall|frames late|header drew" .device/logs/wall.log`.
- Columns (#148): choosing it logs `weather screen columns`; a day tapped logs
  `weather day 0` to `5`, a part `weather part open` or `closed`. A day opened
  for the second time should draw no pictures. The same `grep` shows them.
- Living sky (#154): choosing it logs `weather screen livingSky`. Its sky logs
  `weather sky …`; the pictures log `header drew … pictures in … s, … MB
  kept`. 24 hours logs `weather sky plays the day` and, when it ends or is
  touched, `weather sky stopped`; a finger across the sky logs `weather sky gust
  to the left` or `right`; a day tapped logs `weather day 0` to `5`. Walk it
  with the regression checklist's "Weather on the wall iPad", dragging and
  playing twice, and wait ten minutes before × for the `frames late` line. Then
  `grep -E "weather|stall|frames late|drew|memory|thermal"` on the log.

  Expected: a Frame look drawn in about 0.3 s or less (blown-up header pictures
  took 1.4 s, 2.5 s at most), no `drew` on the second drag or play, no `stall …
  on weather`, up to some 85 MB kept in Frame at worst (45 MB on an ordinary
  day), and memory back down after ×.
- Warnings (#155): choosing them logs `warnings all, an area` (never which), and
  every 20 minutes a reading logs its counts. `dropped` are entries that made no
  sense, `missed` files that couldn't be had; after `warnings failed` the next
  try comes later each time, up to 20 minutes. A tap on the strip logs `weather
  warnings opened`. `grep warnings .device/logs/wall.log`.

  ```
  Hestia[472] <Notice>: warnings read: 1 yellow, 0 orange, 0 red, 0 dropped, 0 missed, in 0.41 s
  ```

- Windsock and Moon (#149): `windsock drew in` is logged when the wind changes,
  off the main thread, never while the sock moves or for a wind it has. The
  weather's `loaded from` line counts the hours with a wind direction and says
  whether there is a place for the Moon, never which. A Moon needs that, `night`
  and `moon` in the header's line.

  ```
  Hestia[472] <Notice>: header night, clouds 1 of 4, moon, to the left, moving
  Hestia[472] <Notice>: windsock drew in 0.03 s
  ```

- Landscape and Effects (#151): choosing in Settings logs `weather effects calm`.
  `header moves …` (`weather sky moves …` on a weather screen) comes whenever the
  set of moving layers changes: how many, of which kinds, and the Effects in
  force; 0 while Home is covered or Still. The windsock is not counted. The
  header's own line names the season, `snow lies`, `smoke` and what flies, and
  the weather's `loaded from` line counts the past hours kept (48 at most). The
  ten-minute `frames late` line ends with the thermal state, and a change of it
  is logged at once.

  ```
  Hestia[472] <Notice>: weather effects all
  Hestia[472] <Notice>: header day, clouds 2 of 4, autumn, smoke, leaves, moving
  Hestia[472] <Notice>: header moves 40 layers: clouds 2, trees 13, smoke 15, leaves 10, effects all
  Hestia[472] <Notice>: thermal state fair
  ```

  Compare half an hour each of All, Calm and Still:
  `grep -E "effects|moves|stall|frames late|thermal" .device/logs/wall.log`. If
  All costs too much, drop first the smoke (three animations a puff), then the
  leaves behind the words, then the trees' sway (they can lean and stand).

- Dial's Home sky (#153): with the Dial theme the same `header` lines come from
  it, with trees, smoke and drifting snow among the movers, as in Frame:
  `grep -E "header |stall|frames late|memory|thermal" .device/logs/wall.log`.

  ```
  Hestia[472] <Notice>: header drew 8 pictures in 0.40 s
  Hestia[472] <Notice>: header day, clouds 4 of 4, winter, smoke, to the left, moving
  Hestia[472] <Notice>: header moves 29 layers: clouds 2, trees 12, smoke 15, effects all
  ```

- Paper's Home (#152): the same `header …`, `header moves …` and `header drew`
  lines, with Paper chosen. To compare it with Frame in the same weather, set Effects
  to All and leave Home up half an hour in each, Paper then Frame: Paper should add no `stall`
  that Frame lacks, and one `header drew` for each new light or weather.

- Presence: every ten minutes a summary gives the frames looked at, the average
  time a frame took and the memory. In steady Ambient with enough light,
  add one second to that average for the approximate time between samples.
  On the wall iPad the trial measured about 1.9–2.5 seconds between samples.
  Time spent unlocked can reduce the count because the camera stops.

- Kept calendar (#102), category `calendar`. With Home Assistant's calendars,
  Home's events from the last good read are kept on the iPad and shown at
  launch until the first read replaces them (or while HA can't be reached).

  ```
  Hestia[472] <Notice>: showing 14 kept events from 35 min ago
  Hestia[472] <Notice>: loaded 14 events in 2.04 s, 5 of 5 calendars confirmed
  ```

- Calendar coverage (#111): `4 of 5 calendars confirmed` on a `loaded` line, or
  `loading events failed`, means Home and Calendar show a line saying whose
  plans may be missing or from when they are, and no empty day is called free.
  The next `loaded … 5 of 5` clears it.

## Crash reports

A crash shows up in the `logs` stream as lines from `ReportCrash` or
`osanalyticshelper` naming Hestia, followed by a new `launch` line when it is
started again. The full report stays on the iPad: **Settings → Privacy &
Security → Analytics & Improvements → Analytics Data → `Hestia-<date>.ips`**,
shared to the Mac with AirDrop ([Apple: Acquiring crash reports and diagnostic
logs](https://developer.apple.com/documentation/xcode/acquiring-crash-reports-and-diagnostic-logs)).
Xcode's Devices window can't read them from an iOS 16 device with Xcode 27.

## What only the screen shows

Check the layout yourself with `scripts/device.sh screenshot`. How it reads from
across the room comes back as numbered check steps in the PR. Ask the owner only
for physical actions and for what only a person can judge. There is no iPadOS 16
simulator here, so what iOS 16 does differently shows only on the iPad.

## Don't

- Don't supervise or erase the iPad outside the [setup guide](../setup-guide.md);
  supervising wipes it.
