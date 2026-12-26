#!/usr/bin/env bash

# Works out what to stamp on a build, as xcodebuild arguments in VERSION_SETTINGS. A clean checkout of the newest release
# tag (YYYY.MM.NNN, see .github/workflows/release.yml) reports that number; anything else reports dev-<commit> and its branch.
# SDC_VERSION in the environment overrides it.
release_version_settings() {
  local repo helper="$HOME/.sdc-update/bin/sdc-update" version="${SDC_VERSION:-}"
  repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
  # The version and the newest release are sdc-update's (SeferDesign/app-utils), the same for every app. Without it, a dev build.
  [[ -n "$version" ]] || version="$("$helper" version "$repo" 2>/dev/null)" || version="dev"

  VERSION_SETTINGS=("SDC_VERSION=$version")
  if [[ "$version" == dev* ]]; then
    VERSION_SETTINGS+=("SDC_BRANCH=$("$helper" version "$repo" --branch 2>/dev/null || true)")
  fi
  echo "Version: $version"
}
