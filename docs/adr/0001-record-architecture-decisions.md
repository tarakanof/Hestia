# ADR 0001: Record architecture decisions

## Status

Accepted

## Context

We need durable, reviewable records of significant decisions so agents and humans
don't relitigate them and so future changes know what to revisit.

## Decision

Use one Markdown ADR per decision in `docs/adr/`, numbered sequentially. This path
is also where Pocock's engineering skills look for prior decisions.

## Consequences

Decisions are versioned with the code. Superseded ADRs are kept and marked
`Superseded by ADR-XXXX` rather than deleted.

## Revisit when

The team adopts a dedicated ADR tool, or the directory becomes unwieldy.
