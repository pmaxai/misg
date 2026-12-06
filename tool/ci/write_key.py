"""Prints the App Store Connect private key from ASC_PRIVATE_KEY (raw .p8 text or base64)."""
import base64
import os
import sys

raw = os.environ.get("ASC_PRIVATE_KEY", "").strip()
if "BEGIN" in raw:
    sys.stdout.write(raw.replace("\\n", "\n") + "\n")
else:
    sys.stdout.write(base64.b64decode(raw).decode("utf-8").strip() + "\n")
