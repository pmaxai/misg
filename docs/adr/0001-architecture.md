# ADR 0001: A pure Dart core with an event-driven simulation

Status: accepted, December 2026

## Context

Spear & Sail starts as an offline solo game but should become an MMO later without a
rewrite (TEC-01, TEC-14). Timers run while the app is closed, so the game must catch up
days of play quickly (NFR-03) and give exactly the same result however often it is
advanced (TEC-05). Saves must be replayable from their command log (TEC-04).

## Decision

- All rules live in `packages/game_core`, a Dart package with no Flutter dependency.
  The app and a future server use the same package.
- Content and balance values are JSON data in `packages/game_content`, never constants
  in code (ECO-12, TEC-02).
- Every player action is a serializable `Command`. `Game.execute` runs it at its time
  and appends it to the log, refused commands included, so a replay is exact.
- The simulation is advanced by `settleTo(time)`: it moves from boundary to boundary,
  where a boundary is a 10-minute tick (scaled by world speed) or an event such as a
  building finishing or troops arriving. Between boundaries every quantity changes at a
  constant rate; rates are recomputed only at boundaries and at commands. This makes
  `settleTo` path-independent: one big step equals many small ones (tested).
- The UI never changes the live world directly. It shows `viewAt(now)`, a copy settled
  to the current moment, and sends commands through the `GameController`.
- Random numbers (combat luck, raid timing) come from a seeded 32-bit generator whose
  state is part of the save, so battles are reproducible and web-safe.
- The world map is generated from the seed and never saved (MAP-01).

## Consequences

- The core is easy to test on any machine; CI runs it on Linux.
- Rates that depend on continuously changing values (citizens and happiness) are
  approximated per tick. That is accurate enough for an idle-style economy.
- Changing world generation breaks old saves; `WorldMap.generatorVersion` and the save
  format version guard against that and every format change needs a migration (OFF-05).
