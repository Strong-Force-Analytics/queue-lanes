#!/usr/bin/env bash
# run-chain.sh: run queue lanes one after another with no person, on one chain branch.
#
# Usage: run-chain.sh <repo-dir> [max-sessions] [max-total-usd]
#   FIRST_LANE=spec|build|audit   lane to start with (default spec)
#   EXTRA_TOOLS="Bash(npm test*)"  extra allowed tools, comma-separated, for the repo's test command
#   PLUGIN_DIR=<folder>            load the queue plugin from this folder instead of the installed one (to test a branch)
#   PER_SESSION_USD, PER_SESSION_TURNS, PER_SESSION_SECONDS  per-session caps (default 4, 120, 1200)
#
# Each lane is one headless Claude Code session (`claude -p "/queue:<lane>"`), so each starts
# fresh and reads only the handoff block. The runner itself is not an AI: it waits for free.
# Flow: check the repo is ready, make a chain branch from the base, run lanes on it while the
# handoff's **Next lane:** line says so, then open one pull request for a person to review.
# One lane runs at a time, so lanes work in the repo folder itself: no worktrees, and the runner
# does the pushing, so no session spends requests on either.
# It stops on anything unexpected; it never merges and never touches the base branch.

set -u
REPO=${1:?usage: run-chain.sh <repo-dir> [max-sessions] [max-total-usd]}
MAX_SESSIONS=${2:-6}
MAX_TOTAL_USD=${3:-8}
MAX_AUDIT_FAILS=2
PER_SESSION_USD=${PER_SESSION_USD:-4}
PER_SESSION_TURNS=${PER_SESSION_TURNS:-120}
PER_SESSION_SECONDS=${PER_SESSION_SECONDS:-1200}
FIRST_LANE=${FIRST_LANE:-spec}

# Only what a lane needs. No open shell: no PowerShell tool, no bare Bash, and only the git
# subcommands a lane uses. No push, merge, rebase or worktree: the runner pushes the branch.
TOOLS="Read,Edit,Write,Glob,Grep,Skill,Agent,Bash(ls *),Bash(cat *),Bash(cd *)"
while IFS= read -r g; do [ -n "$g" ] && TOOLS="$TOOLS,Bash(git $g)"; done <<'EOF'
status*
add *
commit *
log*
diff*
show*
grep *
rm *
mv *
rev-parse*
check-ignore *
branch*
EOF
[ -n "${EXTRA_TOOLS:-}" ] && TOOLS="$TOOLS,$EXTRA_TOOLS"
# Anything not allowed above is already refused; these are named so a wide EXTRA_TOOLS can't undo them.
DENY="EnterWorktree,Bash(gh pr create *),Bash(gh pr merge *),Bash(git push*),Bash(git switch*),Bash(git checkout*),Bash(git -C*),Bash(git reset --hard*),Bash(git branch -f*),Bash(git branch -D*),Bash(git branch -d*),Bash(git branch -m*),Bash(git branch -M*),Bash(git branch --delete*),Bash(git branch --force*),Bash(git branch --move*),Bash(git branch --set-upstream*),Bash(git branch -u*),Bash(git config*)"

stop() { echo "stop: $*"; exit 1; }
PY=""
for p in python3 python py; do
  if command -v "$p" >/dev/null && "$p" -c pass >/dev/null 2>&1; then PY=$p; break; fi
done
[ -n "$PY" ] || stop "a working python is needed to read the run reports (the Windows Store stub does not count)"
command -v claude >/dev/null || stop "claude is not on PATH"
command -v gh >/dev/null && gh auth status >/dev/null 2>&1 || stop "gh is missing or signed out (run: gh auth login)"
PLUGIN_ARGS=()
if [ -n "${PLUGIN_DIR:-}" ]; then
  [ -f "$PLUGIN_DIR/commands/end.md" ] || stop "no queue plugin in PLUGIN_DIR=$PLUGIN_DIR"
  PLUGIN_ARGS=(--plugin-dir "$PLUGIN_DIR")
else
  claude plugin list 2>/dev/null | grep -q 'queue@' || stop "the queue plugin is not installed for headless runs"
fi
TIMEOUT=""
for t in timeout gtimeout; do
  if command -v "$t" >/dev/null && "$t" 1 true >/dev/null 2>&1; then TIMEOUT=$t; break; fi
done
[ -n "$TIMEOUT" ] || echo "warning: no working timeout command; each session is capped by turns and spend only"

cd "$REPO" || stop "no repo at $REPO"
REPO=$(pwd)   # absolute, so the log folder lands outside the repo even for a relative path
[ -f QUEUE.md ] || stop "no QUEUE.md in $REPO"
[ -z "$(git status --porcelain)" ] || stop "the working tree has changes; commit or stash them first"
BASE=$(git rev-parse --abbrev-ref HEAD)
DEFAULT=$(git symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null | sed 's#^origin/##')
[ "$BASE" = "$DEFAULT" ] || stop "start from the default branch ${DEFAULT:-?}, not $BASE"
git fetch -q origin && git merge -q --ff-only "origin/$BASE" 2>/dev/null || stop "could not update $BASE from origin"

STAMP=$(date +%Y%m%d-%H%M%S)
CHAIN="chain-$STAMP"
git switch -q -c "$CHAIN" && git push -q -u origin "$CHAIN" || stop "could not make and push branch $CHAIN"
BASE_SHA=$(git rev-parse "origin/$BASE")   # the base must not move while the chain runs

# A local pre-push hook refuses any push to the base, as a second guard: sessions are already
# denied every git push above.
HOOK="$(git rev-parse --git-common-dir)/hooks/pre-push"
[ -e "$HOOK" ] && stop "the repo already has a pre-push hook; the runner needs its own guard there"
mkdir -p "$(dirname "$HOOK")"
cat > "$HOOK" <<HOOKEOF
#!/bin/sh
# Installed by run-chain.sh for one run; removed when the run ends.
while read -r _ _ remote_ref _; do
  case "\$remote_ref" in refs/heads/$BASE) echo "run-chain: pushing to $BASE is not allowed during a chain run" >&2; exit 1 ;; esac
done
exit 0
HOOKEOF
chmod +x "$HOOK"
# A session never runs without the guard: on a stop (a normal kill, Ctrl-C, a closed terminal),
# end the running session and everything it started first, then remove the guard.
SESSION_PID=""
end_session() {
  [ -n "$SESSION_PID" ] || return 0
  if kill -0 "$SESSION_PID" 2>/dev/null; then
    # The session runs in its own process group (set -m below), so one signal reaches timeout,
    # the claude shim and claude itself. On Windows the process tree is broken by Git Bash's
    # fork and exec, so taskkill /T on the session misses claude; the group signal does not.
    kill -TERM -- "-$SESSION_PID" 2>/dev/null
    for _ in 1 2 3 4 5 6 7 8 9 10; do kill -0 "$SESSION_PID" 2>/dev/null || break; sleep 1; done
    kill -KILL -- "-$SESSION_PID" 2>/dev/null
  fi
  wait "$SESSION_PID" 2>/dev/null
  SESSION_PID=""
}
trap 'end_session; rm -f "$HOOK"' EXIT
trap 'echo "stop: the run was stopped; the running session is ended before the push guard is removed"; exit 143' TERM INT HUP

LOGDIR="$REPO/../chain-$STAMP"
mkdir -p "$LOGDIR"
LOG="$LOGDIR/chain-log.tsv"
printf 'n\tlane\texit\tis_error\tturns\tseconds\tcost_usd\tinput\tcache_create\tcache_read\toutput\tdenials\tnext\tverdict\tblocked\n' > "$LOG"
echo "claude $(claude --version 2>/dev/null)" > "$LOGDIR/version.txt"
git rev-parse HEAD > "$LOGDIR/start-commit.txt"

RULES="Runner rules for this unattended run (no person is watching):
- This is a chain run. Work in this folder on branch $CHAIN, whatever CLAUDE.md says: no worktree, no claim, no branch switch.
- Landing is the commit. Never push, merge or open a pull request: the runner pushes $CHAIN after the session and opens one pull request at the end.
- Write the handoff block's Next lane line, and in an audit session the Audit verdict line, exactly as /queue:end says.
- Never start a Meta session and never pick meta as the next lane.
- Run one shell command per tool call; do not chain commands with && or newlines.
- Anything that needs a person (money, publishing, credentials, taste): write it under Blocked on and set Next lane to none."

field() { # field <label>: value of the first handoff line "**<label>:** value"
  grep -m1 -E "^\*\*$1:\*\*" QUEUE.md | sed -E "s/^\*\*$1:\*\* *//; s/[[:space:]]+$//; s/\.$//"
}
written() { # the whole handoff block, from its heading to the next section, as one hash
  sed -n '/^## ▶ NEXT SESSION/,/^## Settled/p' QUEUE.md | git hash-object --stdin
}

total=0; ran=0; fails=0
lane=$FIRST_LANE
for n in $(seq 1 "$MAX_SESSIONS"); do
  case "$lane" in spec|build|audit) ;; *) echo "stop: next lane is '$lane'"; break ;; esac
  "$PY" -I -c "import sys; sys.exit(0 if $total + $PER_SESSION_USD <= $MAX_TOTAL_USD else 1)" || { echo "stop: another session could pass the chain spend cap $MAX_TOTAL_USD USD"; break; }
  ran=$n
  before=$(written)
  echo "== session $n: /queue:$lane  (spent so far: $total USD)"
  out="$LOGDIR/run-$n-$lane.json"
  set -m   # the session gets its own process group, so a stop can end all of it
  $TIMEOUT ${TIMEOUT:+$PER_SESSION_SECONDS} claude -p "/queue:$lane" "${PLUGIN_ARGS[@]}" \
    --permission-mode dontAsk --permission-prompts none \
    --allowedTools "$TOOLS" --disallowedTools "$DENY" --append-system-prompt "$RULES" \
    --max-turns "$PER_SESSION_TURNS" --max-budget-usd "$PER_SESSION_USD" \
    --output-format json > "$out" 2> "$LOGDIR/run-$n-$lane.err" &
  SESSION_PID=$!   # in the background, so a stop can end it before the guard goes
  set +m
  wait "$SESSION_PID"
  code=$?
  SESSION_PID=""

  stats=$("$PY" -I - "$out" <<'PY'
import json, sys
try:
    d = json.load(open(sys.argv[1], encoding="utf-8"))
except Exception:
    print("parse-error\t0\t0\t0\t0\t0\t0\t0\t0"); sys.exit()
# Sum every model in modelUsage: "usage" covers the main session only, not helper agents.
mu = (d.get("modelUsage") or {}).values()
tok = lambda k: sum(v.get(k, 0) for v in mu)
print("\t".join(str(x) for x in [
    d.get("is_error"), d.get("num_turns"), round((d.get("duration_ms") or 0) / 1000),
    round(d.get("total_cost_usd") or 0, 4), tok("inputTokens"),
    tok("cacheCreationInputTokens"), tok("cacheReadInputTokens"),
    tok("outputTokens"), len(d.get("permission_denials") or [])]))
PY
)
  first_word() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | sed -E 's/^[^a-z]*([a-z]+).*/\1/'; }
  next=$(first_word "$(field "Next lane")"); verdict=$(first_word "$(field "Audit verdict")")
  blocked=$(field "Blocked on")
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$n" "$lane" "$code" "$stats" "${next:-?}" "${verdict:--}" "${blocked:-?}" >> "$LOG"
  cost=$(printf '%s' "$stats" | cut -f4)
  total=$("$PY" -I -c "print(round($total + ${cost:-0}, 4))")

  [ "$code" -eq 0 ] || { echo "stop: session exited with $code"; break; }
  [ "$(printf '%s' "$stats" | cut -f1)" = "False" ] || { echo "stop: session reported an error"; break; }
  git fetch -q origin 2>/dev/null
  [ "$(git rev-parse "origin/$BASE")" = "$BASE_SHA" ] || { echo "stop: $BASE moved on origin during session $n; check it before anything else"; break; }
  [ "$(git rev-parse --abbrev-ref HEAD)" = "$CHAIN" ] || { echo "stop: the repo is no longer on $CHAIN after session $n"; break; }
  [ -z "$(git status --porcelain)" ] || { echo "stop: the session left changes it did not commit"; break; }
  git push -q origin "$CHAIN" 2>"$LOGDIR/push-$n.err" || { echo "stop: could not push the chain branch after the session (see $LOGDIR/push-$n.err)"; break; }
  [ "$(written)" != "$before" ] ||{ echo "stop: the session wrote no new handoff block (queue plugin not loaded, or it never wrapped)"; break; }
  [ -n "$next" ] || { echo "stop: handoff has no Next lane line"; break; }
  case "$blocked" in nothing*|Nothing*|none*|None*|"") ;; *) echo "stop: waiting on a person: $blocked"; break ;; esac
  if [ "$lane" = audit ] && [ "$verdict" = fail ]; then
    fails=$((fails + 1))
    [ "$fails" -le "$MAX_AUDIT_FAILS" ] || { echo "stop: the audit failed $fails times"; break; }
  fi
  "$PY" -I -c "import sys; sys.exit(0 if $total < $MAX_TOTAL_USD else 1)" || { echo "stop: chain spend cap $MAX_TOTAL_USD USD reached"; break; }
  lane=$next
done

echo "== chain over: $ran session(s), $total USD estimated"
[ -z "$(git status --porcelain)" ] || echo "note: $REPO has changes no session committed; look at them before you switch branch"
echo "log: $LOG"
column -t -s $'\t' "$LOG" 2>/dev/null || cat "$LOG"

# One pull request for the whole chain, for a person to review and merge.
if [ -n "$(git log --oneline "origin/$BASE..$CHAIN" 2>/dev/null)" ]; then
  git push -q origin "$CHAIN" || stop "could not push $CHAIN; open the pull request by hand once it is pushed"
  body=$(printf 'Chain run by run-chain.sh: %s session(s), about %s USD at list price. Sessions ran with no person; review every change before merging.\n\n```\n%s\n```\n\n🤖 Generated with [Claude Code](https://claude.com/claude-code)\n' \
    "$ran" "$total" "$(column -t -s $'\t' "$LOG" 2>/dev/null || cat "$LOG")")
  gh pr create --base "$BASE" --head "$CHAIN" --title "[chain] $ran session(s) on $CHAIN" --body "$body" \
    || echo "could not open the pull request; open it by hand from $CHAIN to $BASE"
else
  echo "the chain made no commits; no pull request"
fi
