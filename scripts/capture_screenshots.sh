#!/bin/bash
# Build Sideon, boot an iPhone simulator, and photograph the real UI.
# The app is launched with -screenshotTour, which seeds sample shots and
# walks the screens. This script advances it and saves simctl screenshots.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
mkdir -p "$ROOT/screenshots"

echo "Available device types:"
xcrun simctl list devicetypes | grep -F 'iPhone' || true
echo "Available runtimes:"
xcrun simctl list runtimes available || true

DEVICE_LINE="$(xcrun simctl list devicetypes | grep -F 'iPhone 16 (' | head -1 || true)"
if [[ -z "$DEVICE_LINE" ]]; then
  DEVICE_LINE="$(xcrun simctl list devicetypes | grep -E 'iPhone (16 Pro|15|14) \(' | head -1 || true)"
fi
if [[ -z "$DEVICE_LINE" ]]; then
  echo "No iPhone simulator device type is installed."
  exit 1
fi
DEVICE_TYPE="$(printf '%s\n' "$DEVICE_LINE" | sed -n 's/.*(\(com.apple.CoreSimulator.SimDeviceType[^)]*\)).*/\1/p')"
RUNTIME="$(xcrun simctl list runtimes available | grep -F 'com.apple.CoreSimulator.SimRuntime.iOS-' | tail -1 | sed -n 's/.*\(com.apple.CoreSimulator.SimRuntime.iOS[-A-Za-z0-9]*\).*/\1/p')"
if [[ -z "$DEVICE_TYPE" || -z "$RUNTIME" ]]; then
  echo "Could not resolve device type ($DEVICE_TYPE) or runtime ($RUNTIME)."
  exit 1
fi
echo "Using $DEVICE_TYPE on $RUNTIME"

UDID="$(xcrun simctl create "Sideon Screenshots" "$DEVICE_TYPE" "$RUNTIME")"
echo "Created simulator $UDID"
xcrun simctl boot "$UDID" || true
xcrun simctl bootstatus "$UDID" -b &
BOOT_PID=$!

DERIVED="${RUNNER_TEMP:-/tmp}/SideonScreenshotsDerived"
set +e
xcodebuild \
  -project "$ROOT/Sideon.xcodeproj" \
  -scheme Sideon \
  -destination "platform=iOS Simulator,id=$UDID" \
  -configuration Debug \
  -derivedDataPath "$DERIVED" \
  CODE_SIGNING_ALLOWED=NO \
  ONLY_ACTIVE_ARCH=YES \
  build
BUILD_STATUS=$?
set -e
wait "$BOOT_PID" || true
if [[ "$BUILD_STATUS" -ne 0 ]]; then
  exit "$BUILD_STATUS"
fi

APP="$(find "$DERIVED/Build/Products" -type d -name 'Sideon.app' -path '*iphonesimulator*' -print -quit)"
if [[ -z "$APP" ]]; then
  echo "Sideon.app was not produced."
  find "$DERIVED/Build/Products" -maxdepth 3 -type d -name '*.app' || true
  exit 1
fi
echo "Installing $APP"
xcrun simctl install "$UDID" "$APP"
xcrun simctl privacy "$UDID" grant camera app.sideon.monitor || true
xcrun simctl status_bar "$UDID" override --time "9:41" --batteryState charged --batteryLevel 100 --wifiMode active --wifiBars 3 || true

xcrun simctl terminate "$UDID" app.sideon.monitor || true
xcrun simctl launch "$UDID" app.sideon.monitor -screenshotTour

CONTAINER=""
for _ in $(seq 1 80); do
  if CONTAINER="$(xcrun simctl get_app_container "$UDID" app.sideon.monitor data 2>/dev/null)"; then
    if [[ -d "$CONTAINER" ]]; then
      break
    fi
  fi
  CONTAINER=""
  sleep 0.25
done
if [[ -z "$CONTAINER" ]]; then
  echo "The app data container did not appear."
  exit 1
fi
STATUS="$CONTAINER/Documents/screenshot-status.txt"
COMMAND="$CONTAINER/Documents/screenshot-command.txt"
echo "Status file: $STATUS"

wait_for() {
  local expect="$1"
  local attempt
  for attempt in $(seq 1 180); do
    if [[ -f "$STATUS" ]] && grep -qx "$expect" "$STATUS"; then
      echo "App is ready: $expect"
      return 0
    fi
    sleep 0.5
  done
  echo "Timed out waiting for '$expect'."
  echo "Status: $(cat "$STATUS" 2>/dev/null || echo missing)"
  xcrun simctl io "$UDID" screenshot "$ROOT/screenshots/failure.png" || true
  xcrun simctl spawn "$UDID" log show --last 2m --style compact --predicate 'processImagePath CONTAINS "Sideon"' || true
  exit 1
}

shoot() {
  local step="$1"
  local name="$2"
  wait_for "$step"
  sleep 0.6
  xcrun simctl io "$UDID" screenshot "$ROOT/screenshots/$name"
  printf 'next\n' > "$COMMAND"
}

shoot history 06-shot-history.png
shoot history-driver 07-shot-history-driver.png
shoot setup 01-setup.png
shoot setup-calibration 02-setup-calibration.png
shoot capture 03-capture.png
shoot detail 04-shot-detail.png
shoot detail-replay 14-impact-replay.png
shoot detail-trajectory 05-shot-trajectory.png
shoot detail-topdown 08-shot-topdown.png
shoot detail-normalised 09-shot-normalised.png
shoot detail-actual 12-actual-carry.png
shoot history-dispersion 10-history-dispersion.png
shoot setup-normalise 11-setup-normalise.png
shoot trackman 13-trackman-compare.png
shoot setup-camera 15-camera-position.png
wait_for done

echo "Screenshots:"
ls -la "$ROOT/screenshots"
