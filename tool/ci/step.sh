#!/usr/bin/env bash
# Runs one CI command, mirrors its output to the job log and, if it fails,
# posts the last part of the output as an annotation so the failure can be read
# from the check-run API without opening the raw log.
#
# Usage: tool/ci/step.sh "<title>" <command> [args...]
set -uo pipefail
title="$1"
shift
log="$(mktemp)"
"$@" 2>&1 | tee "$log"
status=${PIPESTATUS[0]}
if [ "$status" -ne 0 ]; then
  python3 "$(dirname "$0")/annotate_tail.py" "$title" "$log"
fi
exit "$status"
