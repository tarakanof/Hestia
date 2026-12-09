# 6. Home Assistant link through the mobile_app API

Date: 2026-12-08

## Status

Accepted

## Context

v1 needs HA only for sensors (battery and charging, so an HA smart plug can
protect an always-plugged battery; presence; screen state) and to show the HA
dashboard. Voice, planned for v2, needs the ESPHome native API.

## Decision

- Sign in with HA's OAuth flow (login page in a system web-auth sheet). The
  `client_id` is a small public web page (GitHub Pages) declaring the
  `hestia://` redirect.
- Register as an HA **mobile_app** device and report sensors through its webhook.
- Show the dashboard in a web view with `?external_auth=1`, giving the frontend
  Hestia's token (no second login).
- The ESPHome native API server is deferred to v2 with voice.

## Consequences

- No listening port on the iPad in v1.
- Uses documented HA APIs: <https://developers.home-assistant.io/docs/api/native-app-integration>,
  <https://developers.home-assistant.io/docs/auth_api>,
  <https://developers.home-assistant.io/docs/frontend/external-authentication>.
- The `client_id` page is `https://tarakanof.github.io/Hestia/`, served from the
  `gh-pages` branch (one `index.html` with
  `<link rel="redirect_uri" href="hestia://auth-callback">`). Changing the repo
  name or owner breaks sign-in until the page and `HAAuthConfig.hestia` move too.
- HA usually runs at a plain-HTTP LAN address, so the app allows local
  networking (`Config/Hestia-Info.plist`), and `HAServer` refuses plain HTTP to
  anything but private, link-local and `.local` addresses.
- v2 adds a second integration path (ESPHome) next to mobile_app.
