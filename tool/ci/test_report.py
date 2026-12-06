"""Summarises a `dart test` / `flutter test` JSON file report as annotations.

Usage: python3 test_report.py <title> <json report file>
Exits non-zero when any test failed or errored, or when the report is missing.
"""
import json
import sys

from annotations import emit


def main() -> int:
    title = sys.argv[1]
    path = sys.argv[2]
    try:
        with open(path, encoding="utf-8") as handle:
            lines = handle.read().splitlines()
    except FileNotFoundError:
        emit("error", title, f"No test report at {path}")
        return 1

    names = {}
    errors = {}
    prints = {}
    failed = []
    passed = 0
    for raw in lines:
        raw = raw.strip()
        if not raw:
            continue
        try:
            event = json.loads(raw)
        except json.JSONDecodeError:
            continue
        kind = event.get("type")
        if kind == "testStart":
            test = event["test"]
            names[test["id"]] = test.get("name", "?")
        elif kind == "error":
            errors.setdefault(event["testID"], []).append(
                event.get("error", "") + "\n" + event.get("stackTrace", "")[:3000]
            )
        elif kind == "testDone":
            if event.get("hidden"):
                continue
            if event.get("result") == "success" and not event.get("skipped"):
                passed += 1
            elif event.get("result") in ("failure", "error"):
                failed.append(event["testID"])
        elif kind == "print":
            prints.setdefault(event.get("testID"), []).append(event.get("message", ""))

    if failed:
        blocks = []
        for test_id in failed:
            printed = "\n".join(prints.get(test_id, []))[-12000:]
            blocks.append(f"✗ {names.get(test_id, test_id)}\n" + "\n".join(errors.get(test_id, [])) + "\n--- output ---\n" + printed)
        emit("error", f"{title}: {len(failed)} failed, {passed} passed", "\n\n".join(blocks))
        return 1
    # Load errors (compile failures) show up as errors on hidden "loading" tests.
    load_errors = [e for tid, e in errors.items() if tid not in failed]
    if load_errors and passed == 0:
        emit("error", f"{title}: tests did not load", "\n\n".join("\n".join(e) for e in load_errors))
        return 1
    emit("notice", title, f"{passed} tests passed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
