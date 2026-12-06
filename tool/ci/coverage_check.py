"""Checks line coverage of an lcov file against a minimum (NFR-10).

Usage: python3 coverage_check.py <lcov.info> <minimum percent>
"""
import sys

from annotations import emit


def main() -> int:
    path = sys.argv[1]
    minimum = float(sys.argv[2])
    per_file = {}
    current = None
    with open(path, encoding="utf-8") as handle:
        for line in handle:
            line = line.strip()
            if line.startswith("SF:"):
                current = line[3:]
                per_file[current] = [0, 0]
            elif line.startswith("DA:") and current:
                hits = int(line[3:].split(",")[1])
                per_file[current][0] += 1
                if hits > 0:
                    per_file[current][1] += 1
    total = sum(v[0] for v in per_file.values())
    hit = sum(v[1] for v in per_file.values())
    percent = 100.0 * hit / total if total else 0.0
    worst = sorted(per_file.items(), key=lambda kv: (kv[1][1] / kv[1][0]) if kv[1][0] else 1)[:12]
    detail = "\n".join(
        f"{(100.0 * h / t if t else 100):5.1f}%  {name.split('/lib/')[-1]}" for name, (t, h) in worst
    )
    message = f"Line coverage {percent:.1f}% ({hit}/{total}), minimum {minimum:.0f}%\nLowest files:\n{detail}"
    if percent < minimum:
        emit("error", "Core coverage too low", message)
        return 1
    emit("notice", "Core coverage", message)
    return 0


if __name__ == "__main__":
    sys.exit(main())
