#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "$(uname -s)" != Darwin ]]; then echo "Mac/Xcode necessario; nessuna IPA creata."; exit 2; fi
command -v xcodebuild >/dev/null
command -v xcodegen >/dev/null
mkdir -p CIOutput
xcodegen generate --spec project.yml
case "${1:-}" in
  package)
    output="$PWD/CIOutput"
    xcodebuild -project AuraForge.xcodeproj -scheme AuraForge -configuration Release -destination 'generic/platform=iOS' -derivedDataPath "$output/DeviceDerived" CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build | tee "$output/device-build.log"
    app="$output/DeviceDerived/Build/Products/Release-iphoneos/AuraForge.app"
    test -f "$app/AuraForge"
    test -f "$app/Info.plist"
    /usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Info.plist"
    file "$app/AuraForge"
    # This is explicitly unsigned. The user must apply a legitimate device signature before installing.
    stage="$(mktemp -d)"
    trap 'rm -rf "$stage"' EXIT
    mkdir -p "$stage/Payload"
    ditto "$app" "$stage/Payload/AuraForge.app"
    (cd "$stage" && /usr/bin/zip -qr "$output/AuraForge-3.0-B85-UNSIGNED.ipa" Payload)
    unzip -tq "$output/AuraForge-3.0-B85-UNSIGNED.ipa"
    (cd "$output" && shasum -a 256 AuraForge-3.0-B85-UNSIGNED.ipa > AuraForge-3.0-B85-UNSIGNED.sha256)
    ;;
  test)
    output="$PWD/CIOutput"
    # Pick an actual available iPhone rather than guessing a simulator name.
    udid="$(xcrun simctl list devices available -j | python3 -c 'import json,sys; d=json.load(sys.stdin)["devices"]; candidates=[(v["name"],v["udid"]) for k,vs in reversed(sorted(d.items())) if "iOS-" in k for v in vs if v.get("isAvailable") and v["name"].startswith("iPhone")]; assert candidates, "No available iPhone simulator"; print(candidates[0][1])')"
    xcrun simctl boot "$udid" || true
    xcrun simctl bootstatus "$udid" -b
    xcodebuild -project AuraForge.xcodeproj -scheme AuraForge -configuration Debug -destination "id=$udid" -derivedDataPath "$output/SimulatorDerived" -resultBundlePath "$output/native-ui.xcresult" -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO test | tee "$output/simulator-test.log"
    xcrun simctl io "$udid" screenshot "$output/native-simulator.png"
    ;;
  *) echo "Use package or test"; exit 2;;
esac
