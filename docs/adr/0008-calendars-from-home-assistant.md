# 8. Family calendars from Home Assistant

Date: 2026-12-08

## Status

Accepted. Supersedes the calendar part of ADR 0005.

## Context

ADR 0005 had the wall iPad sign in to a home Apple ID that family members
share calendars with. In practice each person keeps calendars in their own
account, and adding an account to the iPad (Settings › Calendar › Accounts)
brings the whole account with it: mail, contacts, notes. The owner doesn't want
anyone's account on a shared wall panel, nor a separate Apple ID to look after.
The family's calendars are already in Home Assistant as `calendar.*` entities.

## Decision

- Hestia reads the family calendars from **Home Assistant's calendar entities**
  over the HA link (ADR 0006, #9): the documented REST call
  `GET /api/calendars/<entity_id>?start=…&end=…` for a time range, and the
  WebSocket `calendar/event/subscribe` message for live changes if it holds up
  in testing (otherwise poll every few minutes).
- It shows every HA calendar by default; picking which ones, and their colours,
  belongs in Settings (#8). HA has no calendar colour, so until then Hestia
  gives each calendar one from a fixed palette, stable by entity id.
- The **EventKit** source stays for calendars kept on the iPad itself, and is
  what Hestia shows when HA isn't linked. Both feed the same `CalendarSource`
  protocol and agenda logic.

## Consequences

- Calendars on Hestia need the HA link (#9) first. HA stays optional: without
  it, Hestia shows the iPad's own calendars, usually none.
- No family account, password or token on the iPad beyond Hestia's own HA
  token, which stays in the Keychain.
- Event data now arrives over the owner's HA connection; it is still read-only,
  kept in memory, never logged and never sent anywhere else.
- HA responses are validated like any network input: a malformed event is
  dropped, a malformed response keeps the events already on screen.
- Docs: <https://developers.home-assistant.io/docs/api/rest>,
  <https://developers.home-assistant.io/docs/core/entity/calendar>.

## Update 2026-12-09 (#18): polling, not the WebSocket

- HA's `calendar/event/subscribe` pushes new events only when the entity's
  *state* changes (an event starts or ends), or when an integration calls
  `async_update_event_listeners` after its own edits. An event added in the
  source calendar (Google, CalDAV) can wait until then, so the subscription
  alone isn't a reliable live feed
  (<https://developers.home-assistant.io/docs/core/entity/calendar>).
- Hestia reads the REST API instead: every 5 minutes, a minute after a failed
  read, on a new day, when the app comes back to the front, and when HA is
  signed in. One request lists the calendars, then one per calendar.
- When one calendar fails but read fine for the same range before, its earlier
  events stand in, so one broken account in HA doesn't freeze the others.
- The colour comes from a fixed palette, stable by entity ID and distinct
  while the palette lasts; Settings › Calendars can pick another per calendar
  (kept in UserDefaults: entity IDs and palette indexes only).
- Since #111 every read says how each calendar went, and the panel keeps when
  each was last confirmed: a stand-in, a kept event or a dropped malformed one
  still shows, but no day is called free on it. A calendar nobody in Settings ›
  Family uses and HA no longer lists counts as removed.
- HA 2026.12 sends times with microseconds (`…T15:10:20.237520+00:00`) and
  `null` for a missing `uid`; both are read.
