"""Validates every content file against its JSON schema (TEC-02).

Each packages/game_content/data/<name>.json must match
packages/game_content/schema/<name>.schema.json. Cross-references between files
(for example a building that requires another building) are checked by the Dart
content parser in game_core, which the core tests load.
"""
import json
import pathlib
import sys

import jsonschema

ROOT = pathlib.Path(__file__).resolve().parent.parent
DATA = ROOT / "packages" / "game_content" / "data"
SCHEMA = ROOT / "packages" / "game_content" / "schema"


def main() -> int:
    failures = []
    files = sorted(DATA.glob("*.json"))
    for path in files:
        schema_path = SCHEMA / f"{path.stem}.schema.json"
        if not schema_path.exists():
            failures.append(f"{path.name}: no schema at schema/{schema_path.name}")
            continue
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
            schema = json.loads(schema_path.read_text(encoding="utf-8"))
        except json.JSONDecodeError as error:
            failures.append(f"{path.name}: invalid JSON: {error}")
            continue
        validator = jsonschema.Draft202012Validator(schema)
        for error in sorted(validator.iter_errors(data), key=lambda e: list(e.path)):
            location = "/".join(str(p) for p in error.path) or "(root)"
            failures.append(f"{path.name} at {location}: {error.message}")
    if failures:
        message = "%0A".join(f.replace("%", "%25") for f in failures)
        print(f"::error title=Content schema::{message}")
        print("\n".join(failures))
        return 1
    print(f"{len(files)} content files match their schemas.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
