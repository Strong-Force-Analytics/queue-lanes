---
type: Explanation
title: queue-lanes plugin
description: What the queue plugin does, how to install it, and its commands.
tags: [queue-lanes]
status: stable
generated: { by: "human:Russel", at: "2026-11-26T15:35:00Z" }
verified:
  - { by: human:Towfik, at: 2026-11-30T20:35:01Z }
---

# queue-lanes

A Claude Code plugin that lets every session start knowing what to do and end by telling the
next one where to pick up.

Each repo keeps one to-do file, `QUEUE.md`. You open a session with the command for the kind of
work you want done. Each session closes itself with `/queue:end`, which saves a short note for
the next session and opens a pull request with the work.

With `/queue:chain`, spec, build and audit can also run one after another with no person,
ending in one pull request you review and merge.

## How it works

<p align="center">
  <img src="docs/img/how-it-works.png" alt="How a session works: add ideas, /queue:spec, /queue:build, /queue:end, you review and merge, all around one QUEUE.md file" width="720">
</p>

1. Add ideas and tasks to `QUEUE.md`, by hand or by asking Claude.
2. Run `/queue:spec` to turn them into small, clear tasks.
3. Run `/queue:build` to do them. Open several terminals to work on separate tasks at once.
4. Each session ends by running `/queue:end` itself. Review and merge its pull request, switch
   to your default branch and pull (`git switch main` and `git pull`, with your default branch's
   name if it isn't `main`), then start the next session.

## A typical run

<p align="center">
  <img src="docs/img/typical-run.png" alt="Six sessions in a row: /queue:spec, /queue:build, two /queue:build sessions at once in two terminals, /queue:spec, /queue:build, /queue:audit" width="900">
</p>

When `/queue:end` says two groups of tasks touch different files, open a second terminal and
run `/queue:build` in both. Each session works in its own copy of the repo and opens its own
pull request:

<p align="center">
  <img src="docs/img/parallel-sessions.png" alt="Four terminals on one repo: two builds, an audit and a spec, each in its own worktree, each reading QUEUE.md at the start and opening a pull request at /queue:end" width="900">
</p>

## Install

In Claude Code:

```text
/plugin marketplace add Strong-Force-Analytics/claude-plugins
/plugin install queue@sfa-plugins
```

Then, in your repo:

```text
/queue:init
```

This adds `QUEUE.md`, copies in any existing to-do list, and opens a pull request with the setup.

On a brand-new empty repo there is nothing to open a pull request against, so `/queue:init`
pushes the setup as the first commit on the default branch instead.

Needs `git` and the GitHub CLI (`gh`), signed in.

## Commands

| Command | What it does |
|---|---|
| `/queue:init` | Sets the repo up, once |
| `/queue:spec` | Makes the open decisions and turns ideas into small, clear tasks |
| `/queue:build` | Does the next tasks, each with a check that proves it's finished |
| `/queue:audit` | Checks that the docs and the code still agree, and fixes the gaps |
| `/queue:meta` | Improves the process itself: the commands, rules and scripts |
| `/queue:chain` | Checks the repo is ready, then starts spec, build and audit in a row with no person, in the background |
| `/queue:end` | Saves a note for the next session and opens a pull request. Runs on its own at the end of every session; type it only if a session stopped early |

## Good to know

- **Running lanes in a row.** `/queue:chain` checks the repo, then starts `scripts/run-chain.sh` in
  the background and returns. It runs spec, build and audit one after another on a new `chain-<date-time>` branch,
  each as its own session, and opens one pull request for you to review and merge. It works in
  your repo folder itself, not in worktrees, so nobody should edit that folder or switch its branch
  until it ends. It never pushes to your base branch. Use it only on a low-risk repo with tests.
- **Pull requests by default.** `/queue:end` never merges; you do. A repo where one person works
  alone can switch to pushing directly, with `Land: push` in its `CLAUDE.md`.
- **Adding ideas by hand.** Sessions work in their own copy of the repo, so they can't see
  uncommitted edits in yours. Commit and push a line you add to `## Inbox` before the next
  session, or tell the next session the idea and its `/queue:end` files it. If an uncommitted
  `QUEUE.md` edit blocks `git pull`, run `git stash push -- QUEUE.md` (with your queue's path),
  `git pull`, `git stash pop`; only the queue is set aside, your other edits stay. If the pop
  reports a conflict in `QUEUE.md`, open it, keep only your own new line, delete the `<<<<<<<`,
  `=======` and `>>>>>>>` marker lines, then run `git add QUEUE.md` and `git stash drop`.
- **Optional helpers.** With the
  [architect-crew](https://github.com/Strong-Force-Analytics/architect-crew) plugin installed,
  sessions hand reading, test runs and simple edits to cheaper models.
- **Measuring usage.** `python scripts/session_usage.py --session <id start>` shows what a session
  used, helper agents included, from the session records on your computer. It sends nothing.
- **More detail.** The [visual guide](docs/session-lanes-guide.html) walks through a full day,
  and [Add to an existing repo](docs/add-to-existing-repo.md) shows the setup by hand.

## Credits

The method and the commands are by [Brett Ragozzine](https://github.com/brag42). Packaged as a plugin by
[Strong Force Analytics](https://github.com/Strong-Force-Analytics).

## License

[MIT](LICENSE)
