"""Reports the toolchain and the resolved versions of the app's direct dependencies."""
import json
import pathlib
import re
import subprocess
import sys

from annotations import emit

ROOT = pathlib.Path(__file__).resolve().parents[2]


def main() -> int:
    lines = []
    try:
        raw = subprocess.run(["flutter", "--version", "--machine"], capture_output=True, text=True, check=True).stdout
        info = json.loads(raw[raw.index("{"):])
        lines.append(f"Flutter {info.get('frameworkVersion')} (channel {info.get('channel')}), Dart {info.get('dartSdkVersion')}")
    except Exception as error:  # noqa: BLE001
        lines.append(f"flutter --version failed: {error}")
    lock = ROOT / "app" / "pubspec.lock"
    if lock.exists():
        text = lock.read_text(encoding="utf-8")
        for match in re.finditer(r'^  ([a-z0-9_]+):\n(?:    .*\n)*?    dependency: "direct [a-z]+"\n(?:    .*\n)*?    version: "([^"]+)"', text, re.MULTILINE):
            lines.append(f"{match.group(1)} {match.group(2)}")
    emit("notice", "Toolchain and dependencies", "\n".join(lines))
    return 0


if __name__ == "__main__":
    sys.exit(main())
