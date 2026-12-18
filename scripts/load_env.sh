#!/usr/bin/env bash

# Reads DEVICE_ID and SIMULATOR_ID from a .env file without executing it. Values already set in the environment win.
# DEVICE_ID may list several comma-separated identifiers (install_iphone.sh installs on each).
load_device_env() {
  local config_path="$1"
  local line=""
  local line_number=0
  local seen_device=0
  local seen_simulator=0
  DEVICE_ID="${DEVICE_ID:-}"
  SIMULATOR_ID="${SIMULATOR_ID:-}"

  # A git worktree starts without the git-ignored .env; link it in from the main checkout (a no-op anywhere else).
  local repo_root
  repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
  if [[ ! -e "$config_path" && "$config_path" == "$repo_root/.env" && -x "$repo_root/scripts/worktree-setup.sh" ]]; then
    "$repo_root/scripts/worktree-setup.sh" >&2 || true
  fi

  [[ -f "$config_path" ]] || return 0

  while IFS= read -r line || [[ -n "$line" ]]; do
    line_number=$((line_number + 1))
    line="${line%$'\r'}"
    if [[ "$line" =~ ^[[:space:]]*$ || "$line" =~ ^[[:space:]]*# ]]; then
      continue
    fi
    if [[ "$line" =~ ^DEVICE_ID=([[:xdigit:],-]*)$ && "$seen_device" == 0 ]]; then
      seen_device=1
      if [[ -z "$DEVICE_ID" ]]; then
        DEVICE_ID="${BASH_REMATCH[1]}"
      fi
    elif [[ "$line" =~ ^SIMULATOR_ID=([[:xdigit:]-]*)$ && "$seen_simulator" == 0 ]]; then
      seen_simulator=1
      if [[ -z "$SIMULATOR_ID" ]]; then
        SIMULATOR_ID="${BASH_REMATCH[1]}"
      fi
    else
      echo "Invalid .env line $line_number. Use one unquoted DEVICE_ID (comma-separated for several) and/or SIMULATOR_ID assignment, with optional comments." >&2
      return 1
    fi
  done < "$config_path"
}
