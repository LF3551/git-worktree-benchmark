#!/usr/bin/env bash
# What node_modules costs per worktree: npm ci vs. pnpm vs. an APFS clone of the folder.
# Install scripts are disabled on purpose: this runs third-party packages' metadata only.
# Run it on a volume nothing else writes to (see README), so df deltas are exact.
#   WORK=/Volumes/wtbench/w ./bench-deps.sh
set -euo pipefail
REPO_URL="${REPO_URL:-https://github.com/axios/axios.git}"
WORK="${WORK:?set WORK to an empty scratch directory}"
N="${N:-5}"
PNPM="npx --yes pnpm@${PNPM_VERSION:-12}"
mkdir -p "$WORK"; cd "$WORK"

kb() { du -sk "$1" | cut -f1; }
used_kb() { df -k "$WORK" | awk 'NR==2{print $3}'; }
# APFS frees and allocates lazily: wait until two readings in a row agree.
settled_kb() { local a b; a=-1; while :; do sync; sleep 1; b=$(used_kb); [ "$a" = "$b" ] && break; a=$b; done; echo "$b"; }
now() { python3 -c 'import time; print(time.time())'; }

[ -d js ] || git clone -q --depth 200 "$REPO_URL" js
cd js
git worktree prune
[ -d node_modules ] || npm ci --ignore-scripts --no-audit --no-fund >/dev/null 2>&1
echo "node $(node -v), npm $(npm -v), pnpm $($PNPM --version)"
echo "tracked files KB: $(git ls-files -z | xargs -0 du -ck | tail -1 | cut -f1)"
echo "node_modules KB:  $(kb node_modules)  files: $(find node_modules -type f | wc -l | tr -d ' ')"
echo

round() { # label, per-worktree command (runs inside the new worktree)
  local label="$1"; shift
  local f0; f0=$(settled_kb); local t0; t0=$(now)
  for i in $(seq 1 "$N"); do
    git worktree add -q --detach "$WORK/d$i" HEAD
    ( cd "$WORK/d$i" && "$@" >/dev/null 2>&1 )
  done
  local t1; t1=$(now); local f1; f1=$(settled_kb)
  local du_total=0
  for i in $(seq 1 "$N"); do du_total=$(( du_total + $(kb "$WORK/d$i") )); done
  printf '%-26s %s worktrees: time_s=%s  du_kb=%s  disk_delta_kb=%s\n' "$label" "$N" \
    "$(python3 -c "print(round($t1-$t0,1))")" "$du_total" "$(( f1 - f0 ))"
  for i in $(seq 1 "$N"); do git worktree remove --force "$WORK/d$i"; done
}

SRC="$WORK/js"
round "no dependencies"       true
round "npm ci"                npm ci --ignore-scripts --no-audit --no-fund
round "cp -cR node_modules"   cp -cR "$SRC/node_modules" node_modules
round "cp -R node_modules"    cp -R "$SRC/node_modules" node_modules
round "symlink node_modules"  ln -s "$SRC/node_modules" node_modules

# pnpm: convert the lockfile once, warm the store once, then measure.
STORE="$WORK/pnpm-store"
git worktree add -q --detach "$WORK/warm" HEAD
( cd "$WORK/warm" && $PNPM import >/dev/null 2>&1 && $PNPM install --frozen-lockfile --ignore-scripts --store-dir "$STORE" >/dev/null 2>&1 )
cp "$WORK/warm/pnpm-lock.yaml" "$WORK/pnpm-lock.yaml"
git worktree remove --force "$WORK/warm"
echo "pnpm store KB: $(kb "$STORE")"
pnpm_install() { cp "$WORK/pnpm-lock.yaml" . && $PNPM install --frozen-lockfile --ignore-scripts --store-dir "$STORE"; }
round "pnpm install (warm store)" pnpm_install
