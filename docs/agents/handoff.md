# Handoff: current state

> The durable, committed pointer to where work stands. Agents read this at session
> start and update it at session end.

## Summary

Repository bootstrapped and v1 design agreed (2026-12-08). No app code yet.

- Design spec: `~/Obsidian/Personal/Hestia/Specs/2026-12-08-hestia-v1-design.md`
- Research: `~/Obsidian/Personal/Hestia/Specs/2026-12-08-ios-wall-panel-research.md`
- Decisions: `docs/adr/0002`–`0007`

## Next action

Turn the design spec into GitHub issues (`/to-spec`, `/to-tickets`), following
the spec's delivery order; then slice 1: Xcode project + HestiaKit + CI green.

## Files / areas in progress

- None.

## Risks / open questions

- 2 GB RAM on the target iPad: web view + camera + SwiftUI; measure early.
- Xcode 27 can't debug on iOS 16: confirm Xcode 26.6 side-by-side works.
- HA OAuth `client_id` needs a public page (GitHub Pages) with the redirect link.

## Follow-ups

- Mock-ups of Ambient, Glance and Calendar (`/prototype`) before styling slices 2–4.
