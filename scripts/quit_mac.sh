#!/usr/bin/env bash

# Asks the running Mac app to quit and waits for it, so an install replaces the app on disk while it is not running
# (a running copy keeps the old binary open and the new build would not launch). The app is asked, not killed: if it is
# still running after the wait, this fails and the install leaves the old copy alone.
set -euo pipefail

BUNDLE_ID="${1:-com.seferdesign.rssreader}"

running() {
  osascript -e "application id \"$BUNDLE_ID\" is running" 2>/dev/null | grep -q true
}

running || exit 0
osascript -e "tell application id \"$BUNDLE_ID\" to quit" >/dev/null 2>&1 || true
for _ in $(seq 1 50); do
  running || exit 0
  sleep 0.2
done
echo "The app ($BUNDLE_ID) is still running. Quit it and install again." >&2
exit 1
