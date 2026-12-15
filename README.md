# Hestia

Turn a wall-mounted iPad into a calm home display: the time, the weather and the
family calendar, readable from across the room. It brightens with today's agenda
when someone walks up, goes dark at night, and opens your Home Assistant
dashboard with a tap. Home Assistant is optional.

Runs on iPadOS 16 and later, so older iPads (like the 2017 iPad) can hang on a
wall again.

Status: early development. There is no ready-made download; you build Hestia
with your own Apple Developer account.

Putting it on a wall: [docs/setup-guide.md](docs/setup-guide.md).

## Development

See [AGENTS.md](AGENTS.md) for how work is done here, and
[docs/adr](docs/adr) for decisions.

Requirements: Xcode 26 or later. The app targets iPadOS 16.

```bash
git config core.hooksPath .githooks              # secret scan + cleanup, once per clone
cp Config/Local.xcconfig.example Config/Local.xcconfig   # set DEVELOPMENT_TEAM
./scripts/check.sh                               # HestiaKit + app tests
open Hestia.xcodeproj
```

Testing on a physical iPad running iPadOS 16: see
[docs/testing/device-testing.md](docs/testing/device-testing.md).

## License

[Apache-2.0](LICENSE)
