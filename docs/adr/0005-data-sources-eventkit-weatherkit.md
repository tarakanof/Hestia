# 5. Calendars from EventKit, weather from WeatherKit

Date: 2026-12-08

## Status

Accepted. The calendar part is superseded by ADR 0008 (calendars from Home
Assistant). Since 2026-12-25 the weather source's credit shows only in
Settings › Weather, not on the panel's screens (the owner's choice). WeatherKit's
terms ask for Apple's mark and legal link wherever its data shows, so put them
back on the screens before giving Hestia to anyone else.

## Context

The family uses Apple (iCloud) calendars, which are not in Home Assistant. The
main value of v1 is calendar, weather and screensavers; HA should be optional.

## Decision

- Calendars: read the iPad's own calendars through **EventKit**, read-only. The
  wall iPad signs in to a dedicated home Apple ID that family members share
  calendars with.
- Weather: **Apple WeatherKit** (paid developer account), location set once in
  Settings, cached for offline display, with Apple Weather attribution shown.
  One request asks for the hours of six days (at most 240), for the Weather
  screen's days (#146).
- Hestia works fully without Home Assistant.

## Consequences

- No calendar passwords or CalDAV code in Hestia; EventKit keeps an offline copy.
- Calendar-driven HA automations would need the calendars added to HA separately.
- WeatherKit ties weather to the Apple developer account and its quota.
