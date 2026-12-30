# Weather advice

The serif note on Frame's Ambient and Home (`WeatherNote` in HestiaKit, its
words in `Hestia/Screens/WeatherParts.swift`) says what to wear and take, when
rain or snow comes, and when the wind or the temperature changes. It has at most three
lines and shows times but no measurements; those are on the weather screen.

It uses only the report Hestia already has, from the source chosen in Settings
(Automatic, Apple Weather or Home Assistant).

## What it knows

| | Home Assistant | Apple Weather |
|---|---|---|
| Feels like | now, and by the hour when the integration gives it | now and by the hour |
| Wind and gusts | in any unit HA has; left out when the entity names no unit | always a speed, gusts when known |
| Cloud cover | when the integration gives it | always |
| Daylight | from `sunny`, `clear-night` or the hour's `is_daytime`, else `sun.sun` | always |
| Sunrise and sunset | the next of each from `sun.sun`, when Home Assistant has it | by the day |

An impossible or unreadable wind, cloud cover or feels-like is left out and the
rest is kept. A temperature, time, rain chance or amount that can't be one still
fails the whole read, so Automatic goes on to Apple Weather.

## Rules

The outlook is the next **12 hours by the clock**, however many entries the source has.

| Line | Rule |
|---|---|
| Warm coat / coat / jacket | the coldest temperature or feels-like, now or ahead: up to 0 °C / 10 °C / 17 °C |
| No jacket needed | warmer than 17 °C for at least 6 hours of forecast in a row |
| Umbrella | rain ahead, and the wind in every rainy hour is known not to be strong |
| Raincoat, or a hood with a coat | strong wind in any rainy hour |
| Umbrella or raincoat | rain, and the wind in some rainy hour isn't known |
| Boots | snow or sleet ahead |
| Windy | gusts from 14 m/s (50 km/h), or wind from 10.8 m/s (Beaufort 6), or a windy sky when the gusts aren't known |
| Warmer / colder from | the first hour at least 5 °C from now that also asks for other clothes; only when there is no wind line |

An hour is wet as on the weather screen: its sky says so, or the chance is 50 %
or more under a sky that isn't clear, or at least 0.1 mm is expected.

**Columns** (#148) gives the same advice for each part of a day: the same
thresholds over that part's hours only, so an evening can ask for a warm coat
while the afternoon needs a jacket. "No jacket needed" there needs the whole of
what is left of the part, at most 6 hours. It names the wind only when it is
strong by the rule above, with the figure that made it so.

## What it doesn't know, it doesn't promise

- **A missing hour isn't dry.** "No rain ahead" needs all 12 hours; with fewer,
  "No rain before 18:00" ends where the unbroken hours end. An hour with an
  unknown sky and no chance or amount counts as missing. Without the next hours:
  "Rain forecast unavailable".
- **A missing wind isn't calm.** The note never says it is calm. Wind from 8 m/s
  without gusts counts as not known.
- **Now** is the reading and the forecast's hour underway together: rain or strong
  wind in either counts. The reading replaces a missing hour, not an hour that
  says nothing.
- **Rain after a gap** is "around 18:00", not "from"; rain now with no known end
  is "Rain now".
- **An old report** (40 minutes, when its age shows) no longer counts as the
  weather now and promises no dryness: "Forecast out of date". Rain or snow it
  saw coming is still named.

## Examples at the edges

| Forecast | Note |
|---|---|
| 10 °C all day / 10.1 °C all day | Coat / Jacket |
| 3 °C at 07:00, 9 °C at 10:00, 12 °C at 11:00 | Coat, "Warmer from 11:00" |
| Rain at 16:00, gusts 13.9 m/s / 14 m/s | Umbrella / raincoat or hood |
| Rain at 16:00, wind 7.9 m/s / 8 m/s, no gusts given | Umbrella / umbrella or raincoat |
| Rain now, snow at 17:00 | Umbrella, boots, "Rain now, snow from 17:00" |
| Rain now, dry at 15:00, snow at 17:00 | "Rain until 15:00. Snow from 17:00." |
| Dry for 11 hours from 14:00, then nothing | "No rain before 01:00" |
| Dry, fetched 39 / 40 minutes ago | "No rain ahead" / "Forecast out of date" |
