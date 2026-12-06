"""Posts the tail of a log file as a GitHub Actions error annotation.

Usage: python3 annotate_tail.py <title> <log file> [max lines]
"""
import sys

from annotations import emit


def main() -> None:
    title = sys.argv[1]
    path = sys.argv[2]
    max_lines = int(sys.argv[3]) if len(sys.argv) > 3 else 150
    with open(path, encoding="utf-8", errors="replace") as handle:
        lines = handle.read().splitlines()
    tail = "\n".join(lines[-max_lines:])
    emit("error", title, tail)


if __name__ == "__main__":
    main()
