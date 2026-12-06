#!/usr/bin/env bash
# Builds, signs and uploads the iOS app to TestFlight.
#
# Signing is managed by Xcode in the cloud, authenticated with the App Store
# Connect API key, so no certificates or profiles are stored in the repository.
# Needs: ASC_KEY_ID, ASC_ISSUER_ID, ASC_PRIVATE_KEY, APPLE_TEAM_ID, BUILD_NUMBER.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"

key_dir="$HOME/private_keys"
mkdir -p "$key_dir"
key_path="$key_dir/AuthKey_${ASC_KEY_ID}.p8"
python3 "$here/write_key.py" > "$key_path"
chmod 600 "$key_path"

team="${APPLE_TEAM_ID:-}"
if [ -z "$team" ]; then
  echo "::error title=TestFlight::APPLE_TEAM_ID is not set, so the app cannot be signed."
  exit 1
fi

auth=(-allowProvisioningUpdates
  -authenticationKeyPath "$key_path"
  -authenticationKeyID "$ASC_KEY_ID"
  -authenticationKeyIssuerID "$ASC_ISSUER_ID")

cd "$root/app"
"$here/step.sh" "flutter build ios (release)" \
  flutter build ios --release --no-codesign --build-number="$BUILD_NUMBER" --dart-define=DEV_TOOLS=true

archive="$RUNNER_TEMP/Runner.xcarchive"
"$here/step.sh" "xcodebuild archive" \
  xcodebuild -workspace ios/Runner.xcworkspace -scheme Runner -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$archive" archive \
  "${auth[@]}" DEVELOPMENT_TEAM="$team" CODE_SIGN_STYLE=Automatic

cat > "$RUNNER_TEMP/ExportOptions.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key>
  <string>app-store-connect</string>
  <key>destination</key>
  <string>upload</string>
  <key>signingStyle</key>
  <string>automatic</string>
  <key>teamID</key>
  <string>${team}</string>
  <key>uploadSymbols</key>
  <true/>
  <key>manageAppVersionAndBuildNumber</key>
  <false/>
</dict>
</plist>
EOF

"$here/step.sh" "xcodebuild export and upload" \
  xcodebuild -exportArchive -archivePath "$archive" \
  -exportOptionsPlist "$RUNNER_TEMP/ExportOptions.plist" -exportPath "$RUNNER_TEMP/export" \
  "${auth[@]}"

echo "::notice title=TestFlight::Build ${BUILD_NUMBER} was uploaded. It appears in TestFlight once Apple has processed it (usually 10-30 minutes)."
