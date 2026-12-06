# Add queue lanes to an existing repo

About 15 minutes. One person sets up the repo; every teammate installs the commands once.

## 1. Each teammate, once per machine

```text
/plugin marketplace add Strong-Force-Analytics/claude-plugins
/plugin install queue@sfa-plugins
/plugin install architect-crew@sfa-plugins
```

architect-crew is optional; without it each session does the reading and editing itself.

Check: start Claude Code anywhere and type `/queue` — `/queue:build`, `/queue:spec`, `/queue:meta`, `/queue:audit` and `/queue:end` appear in the list.

The queue file is created with `/queue:init`, which does the setup steps this guide describes.

## 2. One person, in the existing repo


**a. Place the queue.** If the repo already has a `Documentation/` folder, use
`Documentation/planning/QUEUE.md`; otherwise `QUEUE.md` at the repo root. In a monorepo, a project folder may hold its own
`QUEUE.md` (for example `apps/web/QUEUE.md`); launch Claude Code in that folder. The commands look,
in order, for the nearest `QUEUE.md` from the launch folder up to (not including) the repo root,
then `Documentation/planning/QUEUE.md`, then the repo-root `QUEUE.md`.

Start from the template, [`templates/QUEUE.md`](../templates/QUEUE.md) in this repo
(`/queue:init` copies it for you).

Edit the title line, and delete the example rows under `## Build`, `## Spec`, `## Meta` and
`## Audit` (keep the headings and the comment blocks).

**b. Ignore session worktrees.**

```bash
echo ".claude/worktrees/" >> .gitignore
```

In a Node repo, also share `node_modules` with the worktrees, so each lane links to your
installed packages instead of installing its own copy. Put this in `.claude/settings.json`
(merge it into the file if one exists) and add that file to the commit in step e:

```json
{ "worktree": { "symlinkDirectories": ["node_modules"] } }
```

Skip it for npm/pnpm workspaces (a `workspaces` key in `package.json`, or a
`pnpm-workspace.yaml`): their links point at the launch tree's packages, so a worktree would
test the wrong code. For the same reason a Python `.venv` is never shared.

**c. Bring the existing backlog in.** Paste every open item you already track (a `TODO.md`,
issue titles, Trello cards, notes) into `## Inbox`, one line each. Keep links to the source.
Leave sorting for step 3; that is `/queue:spec`'s job. Asking Claude works too:
*"Copy every open item in TODO.md into the ## Inbox section of QUEUE.md, one line each."*

If the repo has a `TODO.md` or similar, either delete it in the same commit or add a line to its
top pointing at `QUEUE.md`, so the team keeps one list.

**d. Point `CLAUDE.md` at it.** Add this section to the repo's `CLAUDE.md` (create the file if
there is none). If your default branch isn't `main`, put its name on the `Land:` line:

```markdown
## Work queue

All pending work lives in `Documentation/planning/QUEUE.md` (adjust the path), sorted into
lanes. Open a session with `/queue:build`, `/queue:spec`, `/queue:meta` or `/queue:audit`; each session wraps itself with `/queue:end` (type it only if a session stopped before wrapping).

Git rules (several sessions can share this repo):
- Stage and commit explicit paths: `git commit -m "..." -- <paths>`.
- Avoid `git add .`, `git commit -a` and a bare `git commit`.
- Commit small; `/queue:end` opens the pull request.

## /end in this repo

- Land: pull request against `main`
<!-- Optional: extra wrap steps, e.g. "re-run scripts/build_docs.py".
     `Land: push` merges and pushes directly instead of opening a pull request. -->
```

**e. Commit and open a pull request.** The commands below use `main`; put your default branch's
name in its place if it is different (for example `master`). Branch off the default branch, not
the branch you happen to be on, so the pull request carries only the setup.

```bash
git fetch origin
git switch -c queue-init origin/main
git add Documentation/planning/QUEUE.md .gitignore CLAUDE.md
git commit -m "[Docs]: add queue lanes (QUEUE.md, CLAUDE.md work-queue section)" -- Documentation/planning/QUEUE.md .gitignore CLAUDE.md
git push -u origin queue-init
gh pr create --fill
git switch main   # the setup is pushed; don't stay on the setup branch
```

Merge it, then switch to your default branch and pull (`git switch main` and `git pull`) before
the first session, so `/queue:spec` reads the queue from the default branch.

If the repo has no commits yet, there is no base branch to open a pull request against. Skip
`git fetch`, `git switch -c queue-init` and `gh pr create`: commit on your default branch and
push it (`git push -u origin main`).

## 3. First session

Run `/queue:spec`. It sorts `## Inbox`: each item becomes a Build, Spec, Meta or Audit row, gets done
on the spot, or is dropped with a reason in the commit. It then packs Build rows into
`Session N` groups and ends with `/queue:end`, which prints which command to run next
(for example `Next: /queue:build ×2`).

From then on: `/queue:build` in as many terminals as `/queue:end` says, `/queue:spec` when the Inbox fills up,
`/queue:audit` now and then, `/queue:meta` when the same friction shows up twice.

## Checks that setup worked

- `QUEUE.md` is at one of the lookup paths and has the seven headings
  (`▶ NEXT SESSION`, `Settled`, `Inbox`, `Build`, `Spec`, `Meta`, `Audit`).
- `git check-ignore .claude/worktrees/x` prints the path.
- Node repo: the first lane's `.claude/worktrees/<name>/node_modules` is a link to your
  `node_modules`, not an empty or missing folder.
- After the first `/queue:spec` + `/queue:end`: the `## ▶ NEXT SESSION` block is filled in, `## Inbox` is
  empty, and at least one Build row carries `[HEAD]`.

## Common questions

- **We already use GitHub Issues / Trello.** Keep them for discussion and outside requests;
  copy what is ready to work on into `## Inbox`. `QUEUE.md` is what Claude sessions read.
- **I added an Inbox line and now `git pull` fails.** Sessions work in their own worktree, so
  they never see uncommitted edits in your checkout. A merged session pull request changes
  `QUEUE.md` too, and git won't overwrite your edit. Run `git stash push -- <queue path>`
  (for example `git stash push -- Documentation/planning/QUEUE.md`), `git pull`, `git stash pop`.
  Only the queue is set aside; your other edits stay where they are. If the pop reports a conflict in `QUEUE.md` (common after `/queue:spec` emptied
  the Inbox), open it, keep only your own new line, delete the `<<<<<<<`, `=======` and `>>>>>>>`
  marker lines, then run `git add QUEUE.md` and `git stash drop`. Next time, commit and push a hand-added line before the next session, or tell
  the next session the idea and its `/queue:end` files it.
- **Monorepo with several projects.** Each project folder may hold its own `QUEUE.md`; launch
  Claude Code in that folder and the lanes work that queue. A session launched at the repo root
  works only the root queue. Each row's `Files` line keeps groups from colliding.
- **Running a chain.** `/queue:chain` runs spec, build and audit one at a time in the project
  folder itself, not in worktrees, on a new `chain-<date-time>` branch. Nobody should edit that
  folder or switch its branch until the run ends; the runner stops if it finds changes no session
  committed.
- **No worktree support in our Claude Code version.** The commands fall back to the current
  checkout; run one session at a time per checkout and follow the git rules above.
