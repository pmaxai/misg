"""Checks the App Store Connect setup for Spear & Sail and registers the bundle ID.

Reads the API key from the environment (ASC_KEY_ID, ASC_ISSUER_ID, ASC_PRIVATE_KEY)
and reports, as annotations, which secrets are present (never their values), whether
the bundle ID and the app record exist, and whether the key can read certificates.
The bundle ID is registered when it is missing. Writes `team_id` to GITHUB_OUTPUT
when it can be found (APPLE_TEAM_ID, or the bundle ID's seed ID).
"""
import base64
import os
import sys
import time

import jwt
import requests

from annotations import emit

BUNDLE_ID = "com.antalyse.misg"
APP_NAME = "Spear and Sail"
API = "https://api.appstoreconnect.apple.com/v1"
SECRETS = ["ASC_KEY_ID", "ASC_ISSUER_ID", "ASC_PRIVATE_KEY", "APPLE_TEAM_ID", "CI_KEYCHAIN_PASSWORD"]


def private_key() -> str:
    raw = os.environ.get("ASC_PRIVATE_KEY", "").strip()
    if "BEGIN" in raw:
        return raw.replace("\\n", "\n")
    try:
        return base64.b64decode(raw).decode("utf-8")
    except Exception:  # noqa: BLE001
        return raw


def token() -> str:
    now = int(time.time())
    payload = {"iss": os.environ["ASC_ISSUER_ID"].strip(), "iat": now, "exp": now + 900, "aud": "appstoreconnect-v1"}
    headers = {"kid": os.environ["ASC_KEY_ID"].strip(), "typ": "JWT"}
    return jwt.encode(payload, private_key(), algorithm="ES256", headers=headers)


def write_output(name: str, value: str) -> None:
    path = os.environ.get("GITHUB_OUTPUT")
    if path:
        with open(path, "a", encoding="utf-8") as handle:
            handle.write(f"{name}={value}\n")


def main() -> int:
    presence = {name: bool(os.environ.get(name, "").strip()) for name in SECRETS}
    emit(
        "notice",
        "Secrets present",
        "\n".join(f"{name}: {'present' if ok else 'missing'}" for name, ok in presence.items()),
    )
    if not all(presence[name] for name in ("ASC_KEY_ID", "ASC_ISSUER_ID", "ASC_PRIVATE_KEY")):
        emit("error", "App Store Connect key", "The API key secrets are incomplete, so Apple checks were skipped.")
        return 1

    try:
        headers = {"Authorization": f"Bearer {token()}"}
    except Exception as error:  # noqa: BLE001
        emit("error", "App Store Connect key", f"Could not sign a token with ASC_PRIVATE_KEY: {type(error).__name__}: {error}")
        return 1

    report = []
    team_id = os.environ.get("APPLE_TEAM_ID", "").strip()

    resp = requests.get(f"{API}/bundleIds", params={"filter[identifier]": BUNDLE_ID}, headers=headers, timeout=30)
    report.append(f"GET bundleIds: HTTP {resp.status_code}")
    bundle = None
    if resp.ok:
        matches = [b for b in resp.json().get("data", []) if b["attributes"]["identifier"] == BUNDLE_ID]
        bundle = matches[0] if matches else None
    else:
        report.append(resp.text[:800])

    if resp.ok and bundle is None:
        body = {"data": {"type": "bundleIds", "attributes": {"identifier": BUNDLE_ID, "name": APP_NAME, "platform": "IOS"}}}
        created = requests.post(f"{API}/bundleIds", json=body, headers=headers, timeout=30)
        report.append(f"POST bundleIds (register {BUNDLE_ID}): HTTP {created.status_code}")
        if created.ok:
            bundle = created.json()["data"]
        else:
            report.append(created.text[:800])

    if bundle is not None:
        seed = bundle["attributes"].get("seedId", "")
        report.append(f"Bundle ID {BUNDLE_ID}: registered (seed {seed})")
        if not team_id and seed:
            team_id = seed

    apps = requests.get(f"{API}/apps", params={"filter[bundleId]": BUNDLE_ID}, headers=headers, timeout=30)
    report.append(f"GET apps: HTTP {apps.status_code}")
    app_exists = False
    if apps.ok:
        data = apps.json().get("data", [])
        app_exists = bool(data)
        if data:
            attrs = data[0]["attributes"]
            report.append(f"App record: '{attrs.get('name')}' id {data[0]['id']} sku {attrs.get('sku')}")
        else:
            report.append("App record: MISSING. Create it in App Store Connect > Apps before TestFlight uploads.")
    else:
        report.append(apps.text[:800])

    if app_exists:
        app_id = apps.json()["data"][0]["id"]
        builds = requests.get(
            f"{API}/builds",
            params={"filter[app]": app_id, "sort": "-uploadedDate", "limit": 5,
                    "fields[builds]": "version,uploadedDate,processingState,expired"},
            headers=headers,
            timeout=30,
        )
        if builds.ok:
            report.append(f"Builds found: {len(builds.json().get('data', []))}")
            for b in builds.json().get("data", []):
                a = b["attributes"]
                report.append(f"Build {a.get('version')}: {a.get('processingState')} (uploaded {a.get('uploadedDate')})")
        else:
            report.append(f"GET builds: HTTP {builds.status_code}")

    certs = requests.get(f"{API}/certificates", params={"limit": 50}, headers=headers, timeout=30)
    report.append(f"GET certificates: HTTP {certs.status_code}")
    if certs.ok:
        kinds = [c["attributes"].get("certificateType") for c in certs.json().get("data", [])]
        counts = {k: kinds.count(k) for k in sorted(set(kinds))}
        report.append(f"Certificates visible: {len(kinds)} {counts}")
        for c in certs.json().get("data", []):
            a = c["attributes"]
            if a.get("certificateType") in ("DEVELOPMENT", "DISTRIBUTION"):
                report.append(
                    f"  {a.get('certificateType')}: '{a.get('name')}' / '{a.get('displayName')}' "
                    f"expires {str(a.get('expirationDate'))[:10]}"
                )
    else:
        report.append(certs.text[:500])

    if team_id:
        write_output("team_id", team_id)
        report.append("Team ID: available")
    else:
        report.append("Team ID: unknown")
    write_output("app_exists", "true" if app_exists else "false")

    emit("notice", "App Store Connect", "\n".join(report))
    return 0


if __name__ == "__main__":
    sys.exit(main())
