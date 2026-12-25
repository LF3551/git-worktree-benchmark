# git-worktree-benchmark

Scripts behind the article
[Five Git Worktrees Cost 33 MB. Their node_modules Cost 1.1 GB.](https://www.alekseialeinikov.com/en/blog/topics/programming/git-worktree-what-it-copies-shares-breaks)

Three questions, three scripts:

| Script | Question |
| --- | --- |
| `bench-git.sh` | What does a second working copy cost on disk and in time: `git worktree add` against four clone and copy variants? |
| `bench-deps.sh` | What does `node_modules` cost in five worktrees with `npm ci`, pnpm, a copy-on-write copy, a plain copy and a symlink? |
| `verify-behavior.sh` | What do linked worktrees share (stash, hooks, config, branches) and what breaks (deleted folders, submodules, moved repositories, bare clones)? |

## Run

Disk numbers are the change in used space reported by `df`, so the scripts need a volume
nothing else writes to. On macOS a sparse disk image is enough:

```bash
hdiutil create -size 12g -type SPARSE -fs APFS -volname wtbench /tmp/wtbench.sparseimage
hdiutil attach /tmp/wtbench.sparseimage -mountpoint /tmp/wtbench -nobrowse

WORK=/tmp/wtbench/w ./bench-git.sh
WORK=/tmp/wtbench/w ./bench-deps.sh
WORK=/tmp/wt-behavior ./verify-behavior.sh    # any scratch folder

hdiutil detach /tmp/wtbench && rm /tmp/wtbench.sparseimage
```

Requirements: Git 2.48 or newer, Node.js with npm, Python 3, network access for the two clones.

## What is measured

- `bench-git.sh` clones [git/git](https://github.com/git/git), checks out `v2.52.0`, repacks, and
  creates the second copy three times per method. It prints the median time, the size `du`
  reports and the change in used space.
- `bench-deps.sh` clones [axios/axios](https://github.com/axios/axios) and prepares five worktrees
  per method. Every install runs with `--ignore-scripts`, so no package code is executed. The pnpm
  round converts the lockfile with `pnpm import` and warms a store inside the work folder first.
- `verify-behavior.sh` builds a throwaway repository with an empty global config and prints each
  command with its output.

## Notes

- Timings on a disk image are slower than on the bare SSD. Compare them with each other.
- `cp -cR` (clonefile) is APFS only. On Linux use `cp --reflink=auto` on Btrfs or XFS and adjust
  the script.
- Override the defaults with `REPO_URL`, `TAG`, `RUNS`, `N` and `PNPM_VERSION`.
