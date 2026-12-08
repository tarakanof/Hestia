# Hestia

Turn a wall-mounted iPad into a calm home display: the time, the weather and the
family calendar, readable from across the room. It brightens with today's agenda
when someone walks up, goes dark at night, and opens your Home Assistant
dashboard with a tap. Home Assistant is optional.

Runs on iPadOS 16 and later, so older iPads (like the 2017 iPad) can hang on a
wall again.

Status: early design. Nothing to install yet.

## Development

See [AGENTS.md](AGENTS.md) for how work is done here, and
[docs/adr](docs/adr) for decisions.

```bash
git config core.hooksPath .githooks   # secret scanning, once per clone
./scripts/check.sh
```

## License

[Apache-2.0](LICENSE)
