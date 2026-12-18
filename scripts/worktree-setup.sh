#!/usr/bin/env bash
# Brings the git-ignored files a build needs into a new git worktree (T3 runs this when it creates one, see t3.json).
# Safe to run by hand and to run again: it never overwrites anything already there.
#
# .env holds the simulator and device identifiers. It is git-ignored, so a worktree starts without it and every install
# or `make dev` there would stop at "Set SIMULATOR_ID". It is linked rather than copied, so editing the main checkout's
# .env reaches every worktree.
set -euo pipefail

here=$(git rev-parse --show-toplevel)
# The first entry of `git worktree list` is always the main checkout, wherever this worktree lives.
main=$(git worktree list --porcelain | awk '/^worktree /{print substr($0, 10); exit}')
[ "$here" != "$main" ] || { echo "This is the main checkout: nothing to bring."; exit 0; }

for f in .env; do
  if [ -e "$main/$f" ] && [ ! -e "$here/$f" ]; then
    mkdir -p "$here/$(dirname "$f")"
    ln -s "$main/$f" "$here/$f"
    echo "linked $f"
  fi
done
