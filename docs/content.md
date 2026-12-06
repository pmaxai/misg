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
| `ships.json` | Ships: speed, troop places, cargo, cost in resources and gold, upkeep, build time, how far a voyage charts the fog |
| `research.json` | Research branches and technologies with costs, prerequisites, effects |
| `balance.json` | Global numbers: start values, taxes, happiness, ticks, raids, luck, founding towns, corruption, fog radii, caravan speed |
| `barbarians.json` | Barbarian camps and pirate bases: troops and stock per level, regeneration, raids, convoy risk |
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
- Sea trips (SEA-01): troops march to the best port on their landmass, sail at the
  cog's speed (minus Navigation), and land at the harbor nearest the target. One cog
  carries 40 troop places (a unit takes as many places as its citizens, settlers 20)
  or 500 goods. Goods between towns on the same landmass go by caravan at 15 minutes
  per tile and need no ships.
- Fog of war (MAP-06): a new world shows 18 tiles around the capital; each new town
  charts 8 tiles around itself, a scout 4 tiles along its path, an explorer 6 tiles
  along its route. Camps and town sites in the fog cannot be targeted.
- The tavern pours 2 wine per hour per level and adds 12 happiness per level while it
  has wine. With too little wine it stops pouring until a tick's worth is in store.
- Map generator version 2 (worlds created from M2 on) puts the capital on the coast.
  Older worlds keep generator version 1, so their map never changes.
- Pirates (MAP-08, MIL-09): one base per 12 islands (at least 2) on the islands furthest
  from the capital, level 3 to 10 by distance. A coastal town within 40 sea tiles of a
  base is raided up to 2 times a day at 1× right next to it, falling to 0 at 40 tiles.
  Bases regrow troops in 10 hours and can be raided back by sea.
- Convoys (SEA-07): a sea route passing within 12 tiles of an active base has a 25%
  attack risk per base, at most 60%. Pirates take 30% of the cargo unless the escort
  wins the fight against a fifth of the base's troops.
- Trade routes (SEA-06): each market level allows one route from that town; a route
  ships every 30 minutes or more and waits, showing why, when goods, cogs or escort
  are missing.
- Market (SEA-08): merchants pay or charge the base price ±25%. Every 5,000 units
  bought (sold) push the price 100% up (down), from −50% to +200%; the push halves
  every 24 hours. Each market level carries 400 units per trade.
- Outposts (SEA-05): settlers and 300 gold found one on an outpost site; at most 4.
  No citizens; each resource site of the island yields 6 per hour. Outposts may have
  a port, warehouse, wall and watchtower (the requirements call them dock, storehouse
  and palisade). Staging troops in outposts and "sea range" are not built yet.
- Watchtower: raiders are spotted 1 hour before they arrive, plus half an hour per
  watchtower level; each level also sees 2 tiles further.
- Pacing (checked with the balance simulator, M2): the scripted player, who looks in
  every hour from 7:00 to 23:00, settles the first island on day 3.2 to 3.4 at 1×
  (target: day 3 to 5) and a second one on day 4.5. Idle citizens pay 2 gold per hour.
- Known imbalance for the M3 balancing pass: gold piles up from the middle game on
  (about 14,000 by day 4, 80,000 by day 8 in the simulator) because full resource sites
  leave many citizens idle; stone and iron pile up while wood stays short.
