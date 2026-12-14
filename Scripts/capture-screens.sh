#!/bin/bash
# Screenshots every public screen state in the simulator, so a visual change
# can be compared before and after without a phone.
#
#   Scripts/capture-screens.sh <label>
#
# Writes .artifacts/design/<label>/small/<capture>.png (iPhone SE, every state)
# and .artifacts/design/<label>/large/<capture>.png (Pro Max, every state plus
# two at accessibility3). States come from the Debug-only UI-test fixtures, so
# the screens show seeded data, never a real person's.
#
# SETTLE_SECONDS (default 8) is how long each screen gets to render before the
# screenshot. Fixtures wipe and reseed local data at launch, and onboarding
# needed about 8 s on an iPhone SE simulator; shorter waits caught the home
# screen or a black frame. ONLY="history settings" retakes just those captures.

set -euo pipefail

cd "$(dirname "$0")/.." || exit 1

label="${1:?usage: Scripts/capture-screens.sh <label>}"
settle="${SETTLE_SECONDS:-8}"
only=" ${ONLY:-} "
bundle_id="com.soberprototype.app"
out=".artifacts/design/$label"
derived=".artifacts/design/DerivedData"
app_path="$derived/Build/Products/Debug-iphonesimulator/Sober.app"

simulators=$(Scripts/prepare-ui-simulators.sh)
small_udid=$(printf '%s\n' "$simulators" | awk -F= '/^SOBER_SMALL_UDID=/{print $2}')
large_udid=$(printf '%s\n' "$simulators" | awk -F= '/^SOBER_LARGE_UDID=/{print $2}')
if [ -z "$small_udid" ] || [ -z "$large_udid" ]; then
  echo "Simulator preparation did not return both UDIDs" >&2
  exit 1
fi

# Same locale and motion settings as the UI tests, so captures are stable.
common_args=(-AppleLanguages "(en)" -AppleLocale en_US_POSIX -sober-ui-test-reduce-motion)

# name|launch arguments. Every fixture, plus Home once a baseline is ready,
# which is the state a returning person sees most.
captures=(
  "onboarding|-sober-ui-test-fixture onboarding"
  "home|-sober-ui-test-fixture home"
  "home-ready|-sober-ui-testing -sober-onboarding-complete -sober-baseline-sessions 5"
  # These fixtures seed data but do not change tab; the UI tests pass the tab too.
  "history|-sober-ui-test-fixture history -sober-initial-tab history"
  "settings|-sober-ui-test-fixture settings -sober-initial-tab settings"
  "privacy|-sober-ui-test-fixture privacy"
  "how-results-work|-sober-ui-test-fixture how-results-work"
  "result-signals|-sober-ui-test-fixture result-signals"
  "result-inconclusive|-sober-ui-test-fixture result-inconclusive"
  "result-clear|-sober-ui-test-fixture result-clear"
  "interrupted|-sober-ui-test-fixture interrupted"
  "capture-recovery|-sober-ui-test-fixture capture-recovery"
)
large_only=(
  "home-ax3|-sober-ui-test-fixture home -sober-ui-test-content-size accessibility3"
  "result-signals-ax3|-sober-ui-test-fixture result-signals -sober-ui-test-content-size accessibility3"
)

echo "Building Debug app" >&2
xcrun simctl boot "$small_udid" >/dev/null 2>&1 || true
xcodebuild \
  -project Sober.xcodeproj \
  -scheme Sober \
  -configuration Debug \
  -destination "platform=iOS Simulator,id=$small_udid" \
  -derivedDataPath "$derived" \
  -quiet \
  build

capture_on() {
  local udid="$1" device="$2"
  shift 2

  mkdir -p "$out/$device"
  xcrun simctl boot "$udid" >/dev/null 2>&1 || true
  xcrun simctl bootstatus "$udid" -b >/dev/null
  xcrun simctl status_bar "$udid" override \
    --time "9:41" --dataNetwork wifi --wifiMode active --wifiBars 3 \
    --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100
  xcrun simctl install "$udid" "$app_path"

  # The first launch after an install is slow; take it here so it is not
  # mistaken for a settled screen.
  xcrun simctl launch "$udid" "$bundle_id" "${common_args[@]}" -sober-ui-test-fixture home >/dev/null
  sleep $((settle * 3))
  xcrun simctl terminate "$udid" "$bundle_id" >/dev/null 2>&1 || true
  # A launch issued while the previous process is still exiting can be
  # dropped, which left the home screen in the first capture.
  sleep 2

  local entry name args
  for entry in "$@"; do
    name="${entry%%|*}"
    if [ "$only" != "  " ] && [[ "$only" != *" $name "* ]]; then
      continue
    fi
    # Word-splitting the argument string is intended: it holds flags only.
    read -r -a args <<<"${entry#*|}"
    xcrun simctl launch "$udid" "$bundle_id" "${common_args[@]}" "${args[@]}" >/dev/null
    sleep "$settle"
    xcrun simctl io "$udid" screenshot --type=png "$out/$device/$name.png" >/dev/null 2>&1
    xcrun simctl terminate "$udid" "$bundle_id" >/dev/null 2>&1 || true
    sleep 1
    echo "$device/$name.png" >&2
  done

  xcrun simctl status_bar "$udid" clear
  xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true
}

# One simulator at a time, as in run-ui-tests.sh.
capture_on "$small_udid" small "${captures[@]}"
capture_on "$large_udid" large "${captures[@]}" "${large_only[@]}"

echo "Screenshots in $out" >&2
