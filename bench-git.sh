#!/usr/bin/env bash
# Disk and time: git worktree add vs. clone variants, on a public repository.
# Run it on a volume nothing else writes to (see README), so df deltas are exact.
#   WORK=/Volumes/wtbench/w ./bench-git.sh
set -euo pipefail
REPO_URL="${REPO_URL:-https://github.com/git/git.git}"
TAG="${TAG:-v2.52.0}"
WORK="${WORK:?set WORK to an empty scratch directory}"
RUNS="${RUNS:-3}"
mkdir -p "$WORK"; cd "$WORK"

kb() { du -sk "$1" | cut -f1; }
used_kb() { df -k "$WORK" | awk 'NR==2{print $3}'; }
# APFS frees and allocates lazily: wait until two readings in a row agree.
settled_kb() { local a b; a=-1; while :; do sync; sleep 1; b=$(used_kb); [ "$a" = "$b" ] && break; a=$b; done; echo "$b"; }
now() { python3 -c 'import time; print(time.time())'; }
median() { sort -n | awk '{a[NR]=$1} END{print a[int((NR+1)/2)]}'; }

if [ ! -d main ]; then
  echo "cloning $REPO_URL ..."
  git clone -q "$REPO_URL" main
fi
git -C main switch -q --detach "$TAG"
git -C main gc -q
echo "git:            $(git --version)"
echo "repo:           $REPO_URL @ $TAG"
echo "commits:        $(git -C main rev-list --count HEAD)"
echo "tracked files:  $(git -C main ls-files | wc -l | tr -d ' ')"
echo ".git size KB:   $(kb main/.git)"
echo "checkout KB:    $(( $(kb main) - $(kb main/.git) ))"
echo

measure() { # name, command...
  local name="$1"; shift
  local times=() sizes=() frees=()
  for i in $(seq 1 "$RUNS"); do
    rm -rf "$WORK/t"; git -C main worktree prune
    local f0; f0=$(settled_kb); local t0; t0=$(now)
    "$@" >/dev/null 2>&1
    local t1; t1=$(now); local f1; f1=$(settled_kb)
    times+=("$(python3 -c "print(round($t1-$t0,2))")")
    sizes+=("$(kb "$WORK/t")"); frees+=("$(( f1 - f0 ))")
  done
  printf '%-28s time_s=%s  du_kb=%s  disk_delta_kb=%s\n' "$name" \
    "$(printf '%s\n' "${times[@]}" | median)" \
    "$(printf '%s\n' "${sizes[@]}" | median)" \
    "$(printf '%s\n' "${frees[@]}" | median)"
  rm -rf "$WORK/t"; git -C main worktree prune
}

measure "worktree add"            git -C main worktree add --detach "$WORK/t" "$TAG"
measure "clone --local (hardlink)" git clone --local "$WORK/main" "$WORK/t"
measure "clone --shared"          git clone --shared "$WORK/main" "$WORK/t"
measure "clone --no-hardlinks"    git clone --no-hardlinks "$WORK/main" "$WORK/t"
measure "cp -R (plain copy)"      cp -R "$WORK/main" "$WORK/t"
measure "cp -cR (APFS clone)"     cp -cR "$WORK/main" "$WORK/t"

echo
echo "metadata of one linked worktree:"
git -C main worktree add -q --detach "$WORK/t" "$TAG"
echo "  .git file in worktree: $(cat "$WORK/t/.git")" | sed "s#$WORK#<work>#"
echo "  admin dir KB:          $(kb main/.git/worktrees/t)"
ls main/.git/worktrees/t | sed 's/^/    /'
git -C main worktree remove "$WORK/t"

echo
echo "ten worktrees:"
b=$(kb main/.git)
t0=$(now)
for i in $(seq 1 10); do git -C main worktree add -q --detach "$WORK/w$i" "$TAG"; done
t1=$(now)
total=0; for i in $(seq 1 10); do total=$(( total + $(kb "$WORK/w$i") )); done
echo "  time_s=$(python3 -c "print(round($t1-$t0,2))")  checkouts_kb=$total  .git growth_kb=$(( $(kb main/.git) - b ))"
for i in $(seq 1 10); do git -C main worktree remove "$WORK/w$i"; done

echo
echo "switching instead of a second worktree ($TAG <-> v2.30.0):"
ts=()
for i in $(seq 1 "$RUNS"); do
  t0=$(now); git -C main switch -q --detach v2.30.0; git -C main switch -q --detach "$TAG"; t1=$(now)
  ts+=("$(python3 -c "print(round($t1-$t0,2))")")
done
echo "  round trip time_s=$(printf '%s\n' "${ts[@]}" | median)  files touched=$(git -C main diff --name-only v2.30.0 "$TAG" | wc -l | tr -d ' ')"
