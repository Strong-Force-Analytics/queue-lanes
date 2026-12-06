---
type: Reference
title: queue-lanes changelog
description: What changed in each version of the queue plugin.
tags: [queue-lanes]
status: stable
generated: { by: "human:Russel", at: "2026-11-26T15:35:00Z" }
verified:
  - { by: human:Towfik, at: 2026-11-30T20:35:01Z }
---

# Changelog

## 0.3.0

A full chain now uses about half the tokens, and a build about the same as the work by hand. On one
feature, measured once before and once after, a full chain (spec, build and audit) used 1,215k units
against 2,334k (tokens weighted by type). A build used 544k against 566k by hand. The result passed the same
28 checks both times. One run each way, so the numbers are estimates.

- In a chain run the lanes work in the repo folder on the chain branch, with no worktree, claim,
  merge or push of their own. `scripts/run-chain.sh` pushes the branch after each session. Leave
  the folder alone while a chain runs. Lanes a person starts still use worktrees.
- `/queue:build` makes one queue edit and one commit per group instead of one per row. The commit
  names every row it finishes, so the claim checks and `/queue:audit` still find them. A session
  that dies mid-group leaves its finished rows uncommitted.
- `/queue:spec` checks that every library, test helper and command a row names exists in the repo
  under that exact name, and marks what it could not check `(unverified)`.
- `/queue:build` writes a group itself and sends helpers only for a parallel wave with at least two
  large, separate items. `/queue:spec` marks a wave only when it meets that rule. A group that used
  to run as a wave of small items can take longer by the clock.
- `scripts/session_usage.py` measures what each session used, helper agents included, from the
  session records on your own computer, so anyone can run these numbers again. It sends nothing and
  uses no tokens.
- The runner's default cap per session is doubled, and its turns go from 80 to 120: the measured
  build passed the old spend cap and used 73 turns. The cap for the whole chain is unchanged.

## 0.2.0

Lanes can run one after another with no person: spec, build and audit in a row, ending in one
pull request a person reviews and merges.

- `/queue:end` writes two more handoff lines, `**Next lane:**` and, after an audit,
  `**Audit verdict:**`, in one fixed form a script can read.
- `scripts/run-chain.sh` runs each lane as its own headless session on one chain branch, follows
  the `Next lane` line, and opens one pull request at the end. Sessions get only the git and file
  commands a lane needs, with no open shell, and never push to or merge the base branch. The run
  stops on any error, a session that wrote no handoff, anything waiting on a person, a third
  failed audit, or a spend cap.
- While a chain runs, a local pre-push hook refuses any push to the base branch, and the runner
  stops if the base moves on the remote. A normal stop (a kill, Ctrl-C or a closed terminal) ends
  the running session first, then removes the hook, so no session runs without it.
- `/queue:chain` checks the repo is ready for a chain, then starts the runner detached in the
  background and returns, so no session waits on the chain.
- `/queue:spec` quotes each Inbox line on its row (`**From:**`) and names every part it skips,
  with whole-repo evidence (`**Cut:**`).
- `/queue:audit` checks finished rows against what was asked, writes its own search to challenge
  each cut, checks every option of a tested function, and reports only figures from commands it
  ran. A cut with no evidence fails the audit.
- Lane worktrees fast-forward to the launch branch right after they are entered, since they can
  start from the remote's default branch.
- `/queue:init` rewrites a test command that calls a gitignored folder by a relative path, so it
  works in every lane worktree, when that is safe.

## 0.1.3

Makes the shared `node_modules` swap safe.

- `/queue:build` confirms `node_modules` is a link, removes the link, confirms it is gone, and
  only then installs. An install run through the link would rewrite or delete the shared copy
  every open lane uses. If a check fails, the session stops and reports instead of installing.
- The swap uses the repo's own clean install (`npm ci`, `pnpm install --frozen-lockfile` or
  `yarn install --frozen-lockfile`), and counts pnpm and yarn lockfiles as the lockfile.
- `/queue:end` names the repo's own install in the after-merge line.

## 0.1.2

Parallel lanes stop installing `node_modules` once per worktree.

- `/queue:init` adds `node_modules` to `worktree.symlinkDirectories` in `.claude/settings.json`
  for a Node repo, so each lane worktree links to the launch tree's installed packages instead
  of installing its own copy. It skips npm/pnpm workspaces and Python `.venv` folders, whose
  links would point a worktree at the launch tree's code. A repo already set up gets this by
  adding the setting by hand:
  `{ "worktree": { "symlinkDirectories": ["node_modules"] } }`.
- `/queue:spec` lists the manifest and lockfile in the Files of any row that adds, removes or
  upgrades a dependency, so dependency changes pack into one group and never install in two
  terminals at once.
- `/queue:build` never installs through the shared link. A group that owns the manifest swaps
  the link for its own `npm ci`; a row elsewhere that needs a new package goes to `## Inbox`
  for `/queue:spec` to repack.
- `/queue:end` adds `npm install` to the after-merge line when the session changed the
  manifest, so the shared copy picks up the new packages.

## 0.1.1

Fixes first-run friction found while trying the plugin on a new repo.

- `/queue:init` handles an empty repo: with no commits yet, it pushes the setup as the first
  commit on the default branch instead of failing to open a pull request. A repo counts as
  empty only when it has no commits; if the remote can't be reached, or the remote and the
  local repo disagree about the default branch, it stops and says what to run.
- `/queue:init` always branches the setup off the default branch, so the pull request never
  carries another branch's work. It stops if `CLAUDE.md`, `.gitignore` or the queue file has
  uncommitted changes.
- `/queue:init` switches back to the branch you started on after opening its pull request, and
  the recap names the setup branch. With no `origin` remote it commits on the default branch and
  says how to add a remote and push; in a folder that is not a git repo, or a repo already set
  up, it stops, changes nothing and says what to run next.
- `/queue:init` and `/queue:end` say why no pull request was opened when `gh` is missing or
  signed out, with the fix and a compare link.
- `/queue:end` without a worktree moves the base branch back to `origin/<base>` after carrying
  unpushed session commits onto the session branch, so `git pull` after a squash merge
  fast-forwards instead of diverging. It first checks that the session branch holds every
  commit on the base, and leaves the base alone if one would be lost.
- `/queue:init` and `/queue:end` remind you to run `git switch <base>` and `git pull` after
  merging. `/queue:end` names the branch when it switched to a new one.
- Docs no longer tell you to type `/queue:end` after every session: spec, build, audit and meta
  already run it as their last step. The `CLAUDE.md` work-queue section that `/queue:init` writes
  says the same.
- Docs explain that a line added to `QUEUE.md` by hand must be committed before the next
  session, and how to recover when it blocks `git pull` with `git stash push -- <queue path>`,
  which sets aside only the queue, including a conflict on `git stash pop`.
- Docs say "your default branch" instead of assuming `main`, so repos on `master` work too.
- The starter `QUEUE.md` no longer tells you to copy it and delete the examples, which
  `/queue:init` already does.

## 0.1.0

- First release as a Claude Code plugin, `queue`. The commands are Brett Ragozzine's
  queue-lanes session commands: `/queue:build`, `/queue:spec`, `/queue:audit`, `/queue:meta`
  and `/queue:end`.
- New `/queue:init` sets a repo up: places `QUEUE.md`, ignores session worktrees, brings the
  existing backlog into `## Inbox` and adds the work-queue section to `CLAUDE.md`.
- `/queue:end` lands the session through a pull request against the repo's default branch.
  A repo that wants the original direct push sets `Land: push` in its `## /end in this repo`
  section.
- The commands hand bounded work to the architect-crew plugin's scout, runner and builder.
  The kit's own copies of those agents are gone; without architect-crew, the session does the
  work itself.
- MIT license.
