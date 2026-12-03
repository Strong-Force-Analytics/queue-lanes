---
description: Check the repo is ready for a chain run (spec, build, audit with no person), then start the runner in the background and return
type: Runbook
title: /queue:chain — Start a chain run
tags: [queue-lanes, command]
status: stable
generated: { by: "human:Russel", at: "2026-11-29T15:55:00Z" }
verified:
  - { by: human:Russel, at: 2026-12-01T10:54:08Z }
---

This command **checks, starts the runner and returns.** A chain runs lane after lane, each in a fresh headless session, driven by `scripts/run-chain.sh`. This session starts that script detached in the background and then ends: it never waits on the chain, so it uses no tokens while the chain runs and cannot time out, and closing it does not stop the chain. The stop rules and spend caps live in the script.

Run each check, one line each, `ok` or what to fix. Start nothing unless every check is `ok`.

1. **A queue.** `QUEUE.md` is found the way every lane finds it, and `## Inbox`, `## Spec` or `## Build` holds work.
2. **A clean tree on the base branch.** `git status --porcelain` prints nothing, and the current branch is the default branch (`git symbolic-ref --short refs/remotes/origin/HEAD`, without `origin/`). The chain branches from here.
3. **GitHub signed in.** `gh auth status` succeeds: the runner opens the pull request at the end.
4. **The plugin loads headless.** `claude plugin list` shows `queue@`. A run with plugins turned off would start sessions that cannot open a lane; the runner also stops when a session writes no new handoff block.
5. **Tests run from this folder.** Find the test command in `CLAUDE.md` and check that the program it calls exists. A chain's lanes work in this folder, one at a time, with no worktrees.
6. **No chain already running.** `git worktree list` shows no lane worktree under `.claude/worktrees/`. A lane still open there could be working on the same rows. The runner also refuses to start while another run's pre-push guard is in place.
7. **Low risk.** Ask the user, in one line, to confirm the repo neither trades, moves money nor publishes anything. A chain has no person watching. Wait for the yes.

**Start the runner.** Fill in the real paths and run this as one Bash command from the repo root:

```bash
PLUGIN_DIR="<this plugin's folder>" nohup bash "<this plugin's folder>/scripts/run-chain.sh" "<repo path>" 6 8 > "<repo path>/../chain-console-<YYYYMMDD-HHMMSS>.log" 2>&1 < /dev/null & echo "runner pid $!"
```

- The plugin's folder is `${CLAUDE_PLUGIN_ROOT}`; if that reads empty, take the newest match of `ls -d ~/.claude/plugins/cache/*/queue/*/` .
- `PLUGIN_DIR` makes every lane session load this same plugin folder, so the chain runs the version this command came from. Without it, sessions load whatever queue plugin is installed, and an older one writes no `Next lane` line, so the runner stops after the first session.
- `6` is the most sessions and `8` the most dollars (list price) for the whole chain. Each session is also capped at 4 dollars, 120 turns and 20 minutes (`PER_SESSION_USD`, `PER_SESSION_TURNS`, `PER_SESSION_SECONDS`), and a third failed audit stops the chain.
- When the test command needs a tool the runner does not allow by default, set it in front of `nohup`, not after it (after `nohup` it is read as the command): `EXTRA_TOOLS="Bash(<test command> *)" nohup bash ...`. The runner allows no open shell.
- Set `FIRST_LANE=build` the same way, in front of `nohup`, to skip spec when `## Build` already holds the rows.

**Confirm it started.** Wait about ten seconds, then read the console log once. A `stop:` line means the runner refused to start: show it and stop. A `== session 1` line, or no output yet, means it is running.

**Then return** with:
- the console log path, and that the run's own log folder is `chain-<date-time>/` next to the repo;
- that the runner made branch `chain-<date-time>` from the base, runs spec, build and audit on it as each handoff's `Next lane` says, and opens one pull request for a person to review and merge at the end;
- that the lanes work in this folder on the chain branch, so it should be left alone until the run ends: no edits, no branch switch, no other lane. The runner pushes the branch after each session;
- that it never pushes to the base and never merges;
- the runner's process number, from the `runner pid` line;
- how to stop it early: from Git Bash, a normal `kill <pid>`. A normal stop ends the running session first, then removes the runner's push guard, so no session runs without it. Never a force kill (Task Manager, `taskkill /F` or `kill -9`): that leaves the guard behind. The branch and any pull request stay for review;
- if a force kill left the guard, the next chain refuses to start with "the repo already has a pre-push hook". A repo can have its own pre-push hook, so delete `.git/hooks/pre-push` only when it is the runner's: its second line reads `# Installed by run-chain.sh for one run; removed when the run ends.` Then run `/queue:chain` again. Any other hook is the repo's own: leave it, and the runner can't run on that repo until the two are sorted out.

Do not wait for the chain, poll its log again, or start a lane yourself.
