#!/usr/bin/env bash
# Checks what linked worktrees share and what breaks, on a throwaway repository.
#   WORK=/tmp/wt-behavior ./verify-behavior.sh
set -uo pipefail
WORK="${WORK:?set WORK to an empty scratch directory}"
rm -rf "$WORK"; mkdir -p "$WORK"; cd "$WORK"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
h() { printf '\n### %s\n' "$*"; }
run() { printf '$ %s\n' "$*"; "$@" 2>&1 | sed "s#$WORK#<work>#g" | sed 's/^/  /'; }

git init -q -b main app; cd app
printf 'node_modules/\n.env\n' > .gitignore; echo hello > a.txt
mkdir node_modules; echo x > node_modules/dep.js; echo SECRET=1 > .env
git add .gitignore a.txt; git commit -qm init
git config allow.protocol.file always 2>/dev/null

h "1. add: default branch name, ignored files are not copied"
run git worktree add ../feature
run ls -A ../feature
run git worktree list

h "2. same branch twice is refused"
run git worktree add ../again main
run git -C ../feature switch main

h "3. stash is shared"
echo wip >> a.txt; run git stash
run git -C ../feature stash list
run git -C ../feature stash pop
run git -C ../feature status --short
git -C ../feature checkout -q -- a.txt

h "4. hooks are shared (one .git/hooks for every worktree)"
printf '#!/bin/sh\necho "pre-commit ran in: $(basename "$PWD")"\n' > .git/hooks/pre-commit; chmod +x .git/hooks/pre-commit
echo f > ../feature/f.txt; git -C ../feature add f.txt
run git -C ../feature commit -m "from feature"

h "5. config is shared unless extensions.worktreeConfig is on"
git config user.name shared
run git -C ../feature config user.name
run git config extensions.worktreeConfig true
run git -C ../feature config --worktree user.name only-here
run git -C ../feature config user.name
run git config user.name

h "6. refs: branches and tags shared; HEAD, index, bisect per worktree"
git tag v1
run git -C ../feature tag
run git -C ../feature rev-parse --git-dir --git-common-dir
run git rev-parse --git-path HEAD --git-path refs/heads/main --git-path refs/bisect/bad --git-path FETCH_HEAD --git-path ORIG_HEAD --git-path index --git-path config --git-path hooks --git-path info/exclude --git-path logs/HEAD
( cd ../feature && run git rev-parse --git-path HEAD --git-path refs/heads/main --git-path refs/bisect/bad --git-path FETCH_HEAD --git-path ORIG_HEAD --git-path index --git-path config --git-path hooks --git-path info/exclude --git-path logs/HEAD )

h "7. remove refuses dirty worktrees; deleting the folder leaves a stale entry"
echo dirty > ../feature/untracked.txt
run git worktree remove ../feature
run git worktree add ../gone -b gone
rm -rf ../gone
run git worktree list
run git worktree add ../gone2 gone
run git worktree prune -v
run git worktree add ../gone2 gone
run git branch -d feature

h "8. lock"
run git worktree lock --reason "on a USB disk" ../gone2
run git worktree remove ../gone2
run git worktree list --porcelain
git worktree unlock ../gone2

h "9. moving the main folder breaks links until repair"
cd "$WORK"; mv app app-moved
run git -C gone2 status --short --branch
run git -C app-moved worktree repair
run git -C gone2 status --short --branch
mv app-moved app; git -C app worktree repair >/dev/null 2>&1; cd app

h "10. worktree inside the repository"
run git worktree add .worktrees/inner -b inner
run git status --short
run git -C .worktrees/inner status --short --branch

h "11. submodules"
git init -q -b main "$WORK/lib"; ( cd "$WORK/lib" && echo lib > l.txt && git add l.txt && git commit -qm lib )
git -c protocol.file.allow=always submodule --quiet add "$WORK/lib" vendor/lib; git commit -qm "add submodule"
run git worktree add ../withsub -b withsub
run ls -A ../withsub/vendor/lib
( cd ../withsub && git -c protocol.file.allow=always submodule --quiet update --init )
run ls -A ../withsub/vendor/lib
run git worktree remove ../withsub
run git worktree move ../withsub ../withsub2
run git worktree remove --force ../withsub

h "12. bare clone layout"
cd "$WORK"; git clone -q --bare app/.git hub.git
run git -C hub.git config --get-all remote.origin.fetch
run git -C hub.git worktree add ../hub-main main
run git -C hub-main branch -r

h "13. detached and throwaway"
run git -C app worktree add --detach ../scratch
run git -C scratch status --short --branch

h "14. gc keeps commits that only a worktree's detached HEAD points to"
( cd scratch && echo only > only.txt && git add only.txt && git commit -qm "only in detached worktree" )
C=$(git -C scratch rev-parse HEAD)
git -C app -c gc.reflogExpire=now -c gc.reflogExpireUnreachable=now gc -q --prune=now
run git -C app cat-file -t "$C"
