#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
source "$SCRIPT_DIR/quiet.sh"
source "$SCRIPT_DIR/version.sh"

PROJECT_PATH=""
SCHEME=""
CONFIGURATION="Release"
DESTINATION_DIR="/Applications"

usage() {
  cat <<EOF
Usage: $(basename "$0") [options]

Builds the macOS app, installs the resulting .app into /Applications and opens it.
A running copy is asked to quit first. OPEN=0 installs without opening it.

Options:
  --project <path>        Path to .xcodeproj (default: auto-detect top-level project)
  --scheme <name>         Xcode scheme name (default: rssreader)
  --configuration <name>  Build configuration (default: Release)
  --destination <path>    Install directory for .app (default: /Applications)
  -h, --help              Show this help
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --project)
      PROJECT_PATH="${2:-}"
      shift 2
      ;;
    --scheme)
      SCHEME="${2:-}"
      shift 2
      ;;
    --configuration)
      CONFIGURATION="${2:-}"
      shift 2
      ;;
    --destination)
      DESTINATION_DIR="${2:-}"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage
      exit 1
      ;;
  esac
done

if ! command -v xcodebuild >/dev/null 2>&1; then
  echo "xcodebuild is required but not found in PATH." >&2
  exit 1
fi

cd "$REPO_ROOT"

if [[ -z "$PROJECT_PATH" ]]; then
  shopt -s nullglob
  projects=("$REPO_ROOT"/*.xcodeproj)
  shopt -u nullglob

  if [[ ${#projects[@]} -eq 0 ]]; then
    echo "No .xcodeproj found in $REPO_ROOT" >&2
    exit 1
  fi

  if [[ ${#projects[@]} -gt 1 ]]; then
    echo "Multiple .xcodeproj files found. Specify one with --project." >&2
    printf '  %s\n' "${projects[@]}" >&2
    exit 1
  fi

  PROJECT_PATH="${projects[0]}"
elif [[ ! -d "$PROJECT_PATH" ]]; then
  echo "Project not found: $PROJECT_PATH" >&2
  exit 1
fi

if [[ -z "$SCHEME" ]]; then
  SCHEME="rssreader"
fi

if [[ ! -d "$DESTINATION_DIR" ]]; then
  echo "Destination directory does not exist: $DESTINATION_DIR" >&2
  exit 1
fi

echo "Project: $PROJECT_PATH"
echo "Scheme: $SCHEME"
echo "Configuration: $CONFIGURATION"
echo "Destination: $DESTINATION_DIR"

DERIVED_DATA="$REPO_ROOT/build/release"

# Incremental Swift compilation keeps -O but uses every core and only rebuilds what changed. It gives up some
# cross-file inlining, which a local install does not need. A plain build into a fixed derived-data path (rather than
# an archive) is what lets later installs reuse the previous build.
release_version_settings
run_quiet "Building $SCHEME ($CONFIGURATION)" xcodebuild \
  -project "$PROJECT_PATH" \
  -scheme "$SCHEME" \
  -configuration "$CONFIGURATION" \
  -destination 'generic/platform=macOS' \
  -derivedDataPath "$DERIVED_DATA" \
  -allowProvisioningUpdates \
  SWIFT_COMPILATION_MODE=incremental \
  "${VERSION_SETTINGS[@]}" \
  build

PRODUCTS_DIR="$DERIVED_DATA/Build/Products/$CONFIGURATION"
SOURCE_APP="$(find "$PRODUCTS_DIR" -maxdepth 1 -type d -name '*.app' | head -n 1 || true)"
if [[ -z "$SOURCE_APP" ]]; then
  echo "Could not find the built .app in $PRODUCTS_DIR" >&2
  exit 1
fi

APP_BASENAME="$(basename "$SOURCE_APP")"
DEST_APP="$DESTINATION_DIR/$APP_BASENAME"

# A running copy keeps the old binary open; quit it first so the new one launches. It is asked to quit, not killed,
# so if it stays running the install stops here and the old copy is left alone.
"$SCRIPT_DIR/quit_mac.sh"

echo "Installing $APP_BASENAME to $DESTINATION_DIR"
if [[ -w "$DESTINATION_DIR" ]]; then
  rm -rf "$DEST_APP"
  ditto "$SOURCE_APP" "$DEST_APP"
else
  sudo rm -rf "$DEST_APP"
  sudo ditto "$SOURCE_APP" "$DEST_APP"
fi

echo "Installed: $DEST_APP"

# sdc-update builds what "Update available" asks for from the checkout registered here. A worktree is left out.
helper="$HOME/.sdc-update/bin/sdc-update"
if [[ -x "$helper" && -d "$REPO_ROOT/.git" ]]; then
  "$helper" register "$(defaults read "$DEST_APP/Contents/Info" CFBundleIdentifier)" "$REPO_ROOT" || true
fi

if [[ "${OPEN:-1}" == "1" ]]; then
  open "$DEST_APP"
fi
