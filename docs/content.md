# Content format

All game content lives in `packages/game_content/data/*.json`. Each file has a JSON
schema with the same name in `packages/game_content/schema/`. After any change:

```sh
python3 tool/validate_content.py   # schema check
python3 tool/embed_content.py      # regenerate lib/src/content_data.g.dart
```

CI fails if the generated file is out of date. The Dart parser in `game_core`
(`GameContent.parse`) also checks cross-references, such as a building requiring a
building that does not exist.

| File | Contents |
| --- | --- |
| `resources.json` | Resources and whether they are stored per town or for the whole realm |
| `buildings.json` | Buildings: slot, levels, cost and time formulas, requirements, effects |
| `sites.json` | Resource sites: resource, workers per level, production, upgrade cost |
| `units.json` | Units: class, attack, defence per class, speed, carry, cost, training time |
| `research.json` | Research branches and technologies with costs, prerequisites, effects |
| `balance.json` | Global numbers: start values, taxes, happiness, ticks, raids, luck |
| `barbarians.json` | Barbarian camps: troops and stock per level, regeneration, raids |
| `world.json` | World sizes and island counts |

## Formulas

- Building cost for level `L`: `base * factor^(L-1)`, rounded.
- Building time for level `L`: `baseSeconds * factor^(L-1)`, times the town hall
  build-time effect and research bonuses, divided by world speed.
- Effects are either linear `{"base": b, "perLevel": p}` (value `b + p*L`) or geometric
  `{"base": b, "factor": f}` (value `b * f^L`).
- Site upgrade to level `L`: `woodBase * factor^(L-2)` wood donated.

## Balance notes (proposals, to tune with play-testing)

- All numbers are written for world speed 1; speed multiplies every rate and divides
  every duration.
- The starting region always has a forest, a quarry and a mine, so the first town has
  every base resource. Other mainland regions have a forest and either a quarry or a mine.
- Barbarian camps hold 4 spearmen and 2 axemen per level and refill in 8 hours.
