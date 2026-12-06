"""Fails if the core package depends on Flutter (TEC-01).

The game rules must run on any Dart VM so that tests, the balance simulator and a
later game server can use them unchanged.
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
CORE = ROOT / "packages" / "game_core"
FORBIDDEN = re.compile(r"""import\s+['"](package:flutter|dart:ui|package:flame)""")


def main() -> int:
    problems = []
    pubspec = (CORE / "pubspec.yaml").read_text(encoding="utf-8")
    if re.search(r"^\s*(flutter|flame)\s*:", pubspec, re.MULTILINE):
        problems.append("packages/game_core/pubspec.yaml depends on flutter or flame")
    for path in sorted(CORE.rglob("*.dart")):
        if ".dart_tool" in path.parts:
            continue
        for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), start=1):
            if FORBIDDEN.search(line):
                problems.append(f"{path.relative_to(ROOT)}:{number}: {line.strip()}")
    if problems:
        joined = "%0A".join(problems)
        print(f"::error title=game_core must stay pure Dart::{joined}")
        return 1
    print("game_core is pure Dart.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
