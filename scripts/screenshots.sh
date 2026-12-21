#!/usr/bin/env bash
# Captures demo-mode screenshots for the iPhone Pro, iPhone Duo (closed and open), and Mac in light and dark.
# Output: <out>/<device>-<scheme>-<screen>.png (default out: screenshots/)

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
BUNDLE_ID="com.seferdesign.rssreader"
APP_NAME="Reader"

DEVICES="iphone,duo,duo-open,mac"
SCHEMES="light,dark"
SCREENS="feed,web"
# The first apple.com (Newsroom) article in DemoFeed.json: no ads, paywall, cookie banner, or popup. The other
# sources show a paywall, blocked-ad gaps, or a cookie or donation banner. A number picks an
# index instead.
ITEM=apple.com
SETTLE=10
SCALE=70
OUT="$REPO_ROOT/screenshots"

usage() {
  cat <<USAGE
Usage: $(basename "$0") [options]

Builds the app and captures demo-mode screenshots (see docs/development.md, "Demo mode and screenshots").

Options:
  --devices <list>   Comma list of iphone, duo, duo-open, mac (default: $DEVICES)
                     duo is the Duo closed (outer screen); duo-open is unfolded (inner screen)
  --schemes <list>   Comma list of light, dark (default: $SCHEMES)
  --screens <list>   Comma list of feed, web (default: $SCREENS)
                     feed is the list alone on iPhone and the list with the article on Mac
  --item <n>         Article to open: an index in DemoFeed.json, or a URL host to match (default: $ITEM)
  --settle <secs>    Seconds to wait for thumbnails and web content (default: $SETTLE)
  --scale <percent>  Resize each image to this percentage of its captured size (default: $SCALE; 100 keeps full size)
  --out <dir>        Output directory (default: screenshots/)
  -h, --help         Show this help

iPhone and Duo use dedicated "Screenshots - ..." simulators, created on first use.
DEMO_EXTRA_ARGS adds launch arguments (for example -demo-info opens the article's info pane).
Opening the Duo (duo-open) needs the agent-device CLI on PATH, or AGENT_DEVICE=<path to it>; the simulator has no
simctl command for folding.
The Mac capture needs Screen Recording permission for your terminal.
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --devices) DEVICES="${2:?}"; shift 2 ;;
    --schemes) SCHEMES="${2:?}"; shift 2 ;;
    --screens) SCREENS="${2:?}"; shift 2 ;;
    --item) ITEM="${2:?}"; shift 2 ;;
    --settle) SETTLE="${2:?}"; shift 2 ;;
    --scale) SCALE="${2:?}"; shift 2 ;;
    --out) OUT="${2:?}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 1 ;;
  esac
done

[[ "$SCALE" =~ ^[0-9]+$ && "$SCALE" -ge 10 && "$SCALE" -le 100 ]] || { echo "--scale must be 10 to 100." >&2; exit 1; }

IFS=',' read -ra DEVICE_LIST <<<"$DEVICES"
IFS=',' read -ra SCHEME_LIST <<<"$SCHEMES"
IFS=',' read -ra SCREEN_LIST <<<"$SCREENS"
mkdir -p "$OUT"

needs_ios=0
needs_mac=0
for device in "${DEVICE_LIST[@]}"; do
  case "$device" in
    iphone|duo|duo-open) needs_ios=1 ;;
    mac) needs_mac=1 ;;
    *) echo "Unknown device: $device" >&2; exit 1 ;;
  esac
done

build() {
  xcodebuild -project "$REPO_ROOT/rssreader.xcodeproj" -scheme rssreader -configuration Debug \
    -destination "$1" -derivedDataPath "$2" CODE_SIGNING_ALLOWED=NO build -quiet
}

# Finds or creates the dedicated simulator for a device type; prints its UDID.
simulator_for() {
  local name="$1" device_type="$2" udid
  udid="$(xcrun simctl list devices available | grep -F "    $name (" | head -1 | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/' || true)"
  if [[ -z "$udid" ]]; then
    # Not every runtime supports every device type, so take the first that accepts it.
    local runtime
    while read -r runtime; do
      udid="$(xcrun simctl create "$name" "$device_type" "$runtime" 2>/dev/null)" && break
      udid=""
    done < <(xcrun simctl list runtimes available | grep -E '^iOS' | sed -E 's/.* - (com\.apple[^ ]+)$/\1/')
    if [[ -z "$udid" ]]; then
      echo "Could not create a simulator for $device_type." >&2
      exit 1
    fi
  fi
  echo "$udid"
}

# Downsizes a captured image by SCALE percent; full-resolution PNGs run to several MB each.
shrink() {
  [[ "$SCALE" -lt 100 ]] || return 0
  local width
  width="$(sips -g pixelWidth "$1" | awk '/pixelWidth/ { print $2 }')"
  sips --resampleWidth $((width * SCALE / 100)) "$1" >/dev/null
}

# Folds the Duo simulator to closed or open (the Simulator has no simctl command for it).
fold_duo() {
  local udid="$1" pose="$2"
  local agent_device="${AGENT_DEVICE:-agent-device}"
  command -v "$agent_device" >/dev/null 2>&1 || return 1
  "$agent_device" --platform ios --udid "$udid" --session screenshots-fold open "$BUNDLE_ID" --foreground >/dev/null
  "$agent_device" --platform ios --udid "$udid" --session screenshots-fold fold "$pose" >/dev/null
  "$agent_device" --platform ios --udid "$udid" --session screenshots-fold close >/dev/null 2>&1 || true
}

# Duo captures take the lit panel's display: 1 when closed, 3 when open (the other one is blank).
capture_ios() {
  local device="$1" name="$2" device_type="$3" pose="${4:-}" udid scheme screen screen_arg file display_args=""
  udid="$(simulator_for "$name" "$device_type")"
  echo "==> $name${pose:+ ($pose)} ($udid)"
  xcrun simctl bootstatus "$udid" -b >/dev/null
  case "$pose" in
    closed) fold_duo "$udid" closed || true; display_args="--display=1" ;;
    open)
      if ! fold_duo "$udid" open; then
        echo "    Skipping the open Duo: it needs the agent-device CLI on PATH (or AGENT_DEVICE=<path>)." >&2
        return 0
      fi
      display_args="--display=3" ;;
  esac
  xcrun simctl status_bar "$udid" override --time 9:41 --batteryState charged --batteryLevel 100 \
    --cellularMode active --cellularBars 4 --wifiBars 3 >/dev/null
  xcrun simctl install "$udid" "$IOS_APP"
  # Thumbnails fail to load if the first launch after boot beats the simulator's network, so warm up.
  xcrun simctl launch --terminate-running-process "$udid" "$BUNDLE_ID" -demo-data >/dev/null
  sleep "$SETTLE"
  for scheme in "${SCHEME_LIST[@]}"; do
    xcrun simctl ui "$udid" appearance "$scheme"
    for screen in "${SCREEN_LIST[@]}"; do
      # The open Duo, like the Mac, shows the list beside the detail, so "feed" opens an article too.
      screen_arg="$screen"
      [[ "$pose" == open && "$screen" == feed ]] && screen_arg=web
      xcrun simctl launch --terminate-running-process "$udid" "$BUNDLE_ID" \
        -demo-data -demo-screen "$screen_arg" -demo-item "$ITEM" -demo-appearance "$scheme" ${DEMO_EXTRA_ARGS:-} >/dev/null
      sleep "$SETTLE"
      file="$OUT/$device-$scheme-$screen.png"
      # shellcheck disable=SC2086
      xcrun simctl io "$udid" screenshot --type=png $display_args "$file" >/dev/null
      shrink "$file"
      echo "    $file"
    done
  done
  xcrun simctl status_bar "$udid" clear >/dev/null
  xcrun simctl terminate "$udid" "$BUNDLE_ID" >/dev/null 2>&1 || true
  # Leave the Duo closed, its normal state.
  [[ "$pose" == open ]] && fold_duo "$udid" closed
  return 0
}

capture_mac() {
  local app_pattern="screenshots-mac.*MacOS/$APP_NAME" scheme screen file pid window attempt
  echo "==> Mac"
  for scheme in "${SCHEME_LIST[@]}"; do
    for screen in "${SCREEN_LIST[@]}"; do
      # The Mac layout always shows the list beside the detail, so "feed" opens the first article too.
      local mac_screen="$screen"
      [[ "$screen" == feed ]] && mac_screen=web
      pkill -f "$app_pattern" 2>/dev/null || true
      # Launching the binary directly produces no window; LaunchServices does.
      open -n "$MAC_APP" --args -demo-data -demo-screen "$mac_screen" -demo-item "$ITEM" \
        -demo-appearance "$scheme" ${DEMO_EXTRA_ARGS:-}
      window=""
      for attempt in $(seq 1 30); do
        sleep 1
        pid="$(pgrep -n -f "$app_pattern" || true)"
        [[ -n "$pid" ]] && window="$(swift "$SCRIPT_DIR/mac_window_id.swift" "$pid" 2>/dev/null || true)"
        [[ -n "$window" ]] && break
      done
      if [[ -z "$window" ]]; then
        echo "No window appeared for the Mac app." >&2
        pkill -f "$app_pattern" 2>/dev/null || true
        exit 1
      fi
      sleep "$SETTLE"
      file="$OUT/mac-$scheme-$screen.png"
      screencapture -l "$window" -o -x "$file"
      shrink "$file"
      pkill -f "$app_pattern" 2>/dev/null || true
      echo "    $file"
    done
  done
}

if [[ "$needs_ios" == 1 ]]; then
  echo "==> Building for iOS Simulator"
  build 'generic/platform=iOS Simulator' "$REPO_ROOT/build/screenshots-ios"
  IOS_APP="$REPO_ROOT/build/screenshots-ios/Build/Products/Debug-iphonesimulator/$APP_NAME.app"
fi
if [[ "$needs_mac" == 1 ]]; then
  echo "==> Building for macOS"
  build 'platform=macOS' "$REPO_ROOT/build/screenshots-mac"
  MAC_APP="$REPO_ROOT/build/screenshots-mac/Build/Products/Debug/$APP_NAME.app"
fi

for device in "${DEVICE_LIST[@]}"; do
  case "$device" in
    iphone) capture_ios iphone "Screenshots - iPhone 18 Pro" com.apple.CoreSimulator.SimDeviceType.iPhone-18-Pro ;;
    duo) capture_ios duo "Screenshots - iPhone Duo" com.apple.CoreSimulator.SimDeviceType.iPhone-Duo closed ;;
    duo-open) capture_ios duo-open "Screenshots - iPhone Duo" com.apple.CoreSimulator.SimDeviceType.iPhone-Duo open ;;
    mac) capture_mac ;;
  esac
done
echo "Done: $OUT"
