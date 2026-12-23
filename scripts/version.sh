#!/usr/bin/env bash

# Works out what to stamp on a build, as xcodebuild arguments in VERSION_SETTINGS. A clean checkout of the newest release
# tag (YYYY.MM.NNN, see .github/workflows/release.yml) reports that number; anything else reports dev-<commit> and its branch.
# SDC_VERSION in the environment overrides it.
release_version_settings() {
  local repo latest tag_commit="" head version="${SDC_VERSION:-}" refs
  repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

  refs="$(git -C "$repo" ls-remote --tags origin '[0-9]*.[0-9]*.[0-9]*' 2>/dev/null || true)"
  # Offline: the tags this clone already has.
  [[ -n "$refs" ]] || refs="$(git -C "$repo" show-ref --tags -d 2>/dev/null | tr ' ' '\t' || true)"
  latest="$(printf '%s\n' "$refs" | sed -e 's|.*refs/tags/||' -e 's|\^{}$||' | { grep -E '^[0-9]{4}\.[0-9]{2}\.[0-9]{3}$' || true; } | sort | tail -n 1)"
  if [[ -n "$latest" ]]; then
    tag_commit="$(printf '%s\n' "$refs" | awk -F'\t' -v ref="refs/tags/$latest^{}" '$2 == ref { print $1 }')"
    [[ -n "$tag_commit" ]] || tag_commit="$(printf '%s\n' "$refs" | awk -F'\t' -v ref="refs/tags/$latest" '$2 == ref { print $1 }')"
  fi

  if [[ -z "$version" ]]; then
    head="$(git -C "$repo" rev-parse HEAD 2>/dev/null || true)"
    if [[ -n "$head" && "$head" == "$tag_commit" && -z "$(git -C "$repo" status --porcelain --untracked-files=no)" ]]; then
      version="$latest"
    elif [[ -n "$head" ]]; then
      version="dev-$(git -C "$repo" rev-parse --short HEAD)"
    else
      version="dev"
    fi
  fi

  VERSION_SETTINGS=("SDC_VERSION=$version")
  if [[ "$version" == dev* ]]; then
    VERSION_SETTINGS+=("SDC_BRANCH=$(git -C "$repo" branch --show-current 2>/dev/null || true)")
  fi
  echo "Version: $version"
}
