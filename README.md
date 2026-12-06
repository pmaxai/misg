# Spear & Sail

A free-to-play medieval island strategy game for iPhone, iPad and Mac, inspired by
Die Stämme and Ikariam. You grow a village on the mainland into a seafaring realm:
manage citizens and resources, raid barbarian camps, and (from M2) sail out to settle
the islands. The game is played solo and offline; the rules live in a pure Dart core so
they can later run on a server for an MMO.

The requirements live in the product document "Requirements: Spear & Sail (iOS)".
Requirement IDs such as `ECO-04` in code comments point there.

## Repository layout

| Path | What it is |
| --- | --- |
| `packages/game_core` | All game rules in pure Dart: content model, world generation, simulation, commands, combat, saves. Never imports Flutter (checked in CI). |
| `packages/game_content` | Content and balance data as JSON (`data/`), their JSON schemas (`schema/`) and a generated Dart file that embeds them. |
| `app` | The Flutter app (iOS, iPadOS, macOS) with Flame for the town view and the world map. |
| `tool` | Content validation and embedding scripts, CI helpers, and the balance simulator (`tool/simulator`). |
| `docs` | Architecture decisions (`adr/`), content format, how CI and releases work. |

## Getting started

Requirements: Flutter (stable, see `docs/adr/0002-toolchain.md` for the version CI uses),
Python 3 with `jsonschema` for the content checks, Xcode for iOS builds.

```sh
# Core rules and tests (any OS)
cd packages/game_core && dart pub get && dart test

# After changing anything in packages/game_content/data
python3 tool/validate_content.py
python3 tool/embed_content.py

# Balance simulator (TEC-08): a scripted player plays 8 days on 5 worlds and
# reports the day each goal is reached (CI runs it on every push)
cd tool/simulator && dart pub get && dart run bin/simulate.dart --seeds 1,2,3,4,5 --days 8 --log

# The app
cd app && flutter pub get && flutter run
```

Developer tools (time warp, extra resources, frame rate, large test world) are in the
More tab of debug builds and of builds made with `--dart-define=DEV_TOOLS=true`. The
TestFlight builds use that flag until launch preparation (M4).

## CI and releases

Every push runs `.github/workflows/ci.yml`:

1. **Core and content**: schema check, generated file check, pure-Dart check, analyzer,
   tests and at least 90% line coverage (NFR-10).
2. **App analyze and test**: analyzer and widget tests.
3. **App Store Connect check**: confirms the API key works, registers the bundle ID
   `com.antalyse.misg` if needed and checks that the app record exists.
4. **iOS build**: an unsigned release build, or, for pushes to `main` and commits whose
   message contains `[testflight]`, a signed archive uploaded to TestFlight.

Signing is managed by Xcode in the cloud with the App Store Connect API key, so no
certificates or profiles live in the repository. Repository secrets: `ASC_KEY_ID`,
`ASC_ISSUER_ID`, `ASC_PRIVATE_KEY`, `APPLE_TEAM_ID`.

Results are posted as annotations on each check run, so failures can be read without
opening the raw logs.
