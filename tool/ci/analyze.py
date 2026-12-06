"""Runs `dart analyze --format=machine` in a package and turns findings into annotations.

Usage: python3 analyze.py <package dir> <repo-relative prefix>
Fails on any error, warning or info, so the code stays lint-clean.
"""
import os
import subprocess
import sys

from annotations import emit


def main() -> int:
    package_dir = sys.argv[1]
    prefix = sys.argv[2].rstrip("/") + "/"
    proc = subprocess.run(
        ["dart", "analyze", "--format=machine", "."],
        cwd=package_dir,
        capture_output=True,
        text=True,
    )
    output = proc.stdout + "\n" + proc.stderr
    findings = []
    for raw in output.splitlines():
        parts = raw.split("|")
        if len(parts) < 8 or parts[0] not in ("ERROR", "WARNING", "INFO"):
            continue
        severity, _kind, code, path, line, col, _length = parts[:7]
        message = "|".join(parts[7:])
        abs_pkg = os.path.abspath(package_dir)
        rel = os.path.relpath(path, abs_pkg) if os.path.isabs(path) else path
        findings.append((severity, code, prefix + rel, int(line), int(col), message))

    if proc.returncode != 0 and not findings:
        emit("error", f"dart analyze failed in {prefix}", output[-20000:])
        return 1

    summary_lines = []
    for index, (severity, code, path, line, col, message) in enumerate(findings):
        summary_lines.append(f"{severity} {path}:{line}:{col} [{code}] {message}")
        if index < 9:
            level = "error" if severity == "ERROR" else "warning"
            emit(level, f"{code}", message, path, line, col)
    if findings:
        emit("notice", f"Analyzer findings in {prefix} ({len(findings)})", "\n".join(summary_lines))
        print("\n".join(summary_lines))
        return 1
    print(f"No analyzer findings in {prefix}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
