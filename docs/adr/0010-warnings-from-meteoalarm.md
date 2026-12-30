# 10. Official weather warnings, straight from MeteoAlarm

Date: 2026-12-25

## Status

Accepted.

## Context

The panel should show the official warnings for where the family lives (#155):
now, later today and on the coming days, with what to do. Three ways to get them:

- **Home Assistant's MeteoAlarm integration** is one binary sensor with the most
  severe current warning. The others, and those of the coming days, are missing,
  and it would need Home Assistant, which is optional.
- **WeatherKit's alerts**: Apple doesn't confirm that they cover Serbia.
- **MeteoAlarm itself** (EUMETNET): Serbia's weather service (RHMZ) publishes
  its warnings there, and anyone can read the feed without a key.

MeteoAlarm has two feeds for Serbia. The JSON one was 1.2 MB on 2026-12-25, nearly
all of it green ("no warning"). The Atom one names only warnings above green, in
a few KB, each with a CAP 1.2 file of about 5 KB.

## Decision

- Read `https://feeds.meteoalarm.org/feeds/meteoalarm-legacy-atom-serbia` and
  the CAP files of the chosen area, from the iPad (`MeteoAlarm` in HestiaKit,
  `MeteoAlarmFetch`). No new dependency: `URLSession` and `XMLParser`.
- **The area is chosen in Settings**, one of RS001 to RS011. The feed gives no
  coordinates, and a wrong guess would hide a warning. Until it is chosen, and
  while Warnings is Off, nothing is asked.
- **What is sent**: requests for public addresses, with the name `Hestia` and no
  version, cookies or keys. The feed is the whole country's and the area is
  picked out on the iPad. MeteoAlarm sees the panel's IP address, as any server
  does, and from the files opened it could tell which area interests it. Nothing
  about the household, its place or its calendar is in a request, and the log
  never says which area.
- **It fails closed**. Only HTTPS, only that host and that path for files, no
  redirects, no document type in the XML, at most 1 MB of feed, 128 KB a file and
  60 files. An entry with an unknown level or kind, times that are missing or
  reversed, a list of replaced messages that can't be read whole, or nothing to say
  is dropped and the others stay.
- **Later messages replace earlier ones** through CAP's `references`, whether an
  update, a cancellation or one back to green. A warning that is over is left out
  by the clock, not by the next reading.
- **Never "no warnings"**. The screens show warnings or nothing. Settings says
  when the feed was last read and what went wrong.
- **The weather's rhythm**: every 20 minutes, waiting longer after each failure.
  A CAP file never changes, so it is read once.

### MeteoAlarm's terms

Read on 2026-12-25 at
<https://meteoalarm.org/en/live/page/terms-and-conditions> (last updated
15 March 2024). They are equivalent to CC BY 4.0 with conditions of their own.
Hestia meets them so:

| They ask | Hestia |
|---|---|
| Name the national service, for one country's warnings | The sheet names the sender given in the warning; Settings says RHMZ Serbia |
| The time of issue with the information | In the sheet, for each warning |
| A link to www.meteoalarm.org | The address is in the sheet's credit as text: a wall panel locked to one app has nowhere to open it |
| Their notice about delays | In the sheet's credit, in their words ("this website" is Hestia) |
| Changed information only beside the same, unchanged | Kind, level and hours are translated; the headline, description and instruction are shown as issued |
| Redistributors pass it on within 5 minutes on average, 10 at most | See below |

The last one is for those who redistribute the information in their operations.
Our reading: a panel that reads the public feed for its own screen passes it on to
nobody, so 20 minutes is allowed. A delay matters little here, since warnings are
mostly issued hours ahead. **Anyone who offers Hestia as a service, or relays the
feed through a server, must read this again.** `WeatherRefresh.interval` is the
number to change.

## Consequences

- The parser has read real warnings only from Croatia's feed, checked by hand:
  Serbia's was empty on 2026-12-25.
- Warnings work without Home Assistant, for Serbia only. Another country needs
  its feed, its areas and its service's name.
- MeteoAlarm calls the Atom feed "legacy". If it goes away, Settings says the
  warnings can't be read, and the JSON feed or their API is the next choice.
- Texts come in English, Serbian Cyrillic and Serbian Latin. A Russian app shows
  the Latin ones and says so.
- A message that corrects a warning but can't be understood is dropped, and what
  it replaced is no longer in the feed: Settings says some couldn't be read.
