#!/usr/bin/env python3
"""Measure what Claude Code sessions use, from the session records on this machine.

Usage: python scripts/session_usage.py [--days 14] [--project <text in the folder name>] [--session <id start>] [--json]

Reads ~/.claude/projects/*/<session>.jsonl, and the helper agents' records beside it, and prints
one line per session: its kind (a queue lane or a normal session), the context size at its first
request, how it grew, and the tokens it used. Nothing is sent anywhere and no tokens are spent.

Each request re-reads the whole context, so a session's total is far larger than its size. To add
up the kinds of token, `units` weighs them by list price, in Opus 5.5 input tokens (PRICES). The
prices were worked out from the costs Claude Code itself reported, and match them. How the subscription limit weighs tokens is not published, so `units` is an estimate of it:
read the limit itself with `claude -p "/usage"` before and after a run (it uses no tokens).

To compare lanes with work by hand, run the same task each way and pass each run's session id with
--session; a run whose first request found part of its context already cached starts cheaper.
"""
import argparse, collections, datetime as dt, glob, json, os, re, statistics as st

ROOT = os.path.expanduser("~/.claude/projects")
KINDS = ("input", "write_5m", "write_1h", "read", "output")
PRICES = {  # list price per million tokens; a model not named here counts as Opus 5.5
    "claude-opus-5-5": (4, 5, 8, 0.2, 20), "claude-sonnet-5": (2, 2.5, 4, 0.2, 10),
    "claude-haiku-4-5": (1, 1.25, 2, 0.1, 5)}


def weights(model):
    p = next((v for m, v in PRICES.items() if (model or "").startswith(m)), PRICES["claude-opus-5-5"])
    return {k: x / PRICES["claude-opus-5-5"][0] for k, x in zip(KINDS, p)}
LANE = re.compile(r"<command-name>/?queue:(spec|build|audit|meta|chain|init|end)")


def requests(path):
    """One entry per request. A reply is written as several lines with one id; the last one counts."""
    out, first_text = collections.OrderedDict(), None
    for line in open(path, encoding="utf-8", errors="ignore"):
        try:
            e = json.loads(line)
        except ValueError:
            continue
        m = e.get("message") or {}
        if first_text is None and e.get("type") == "user" and not e.get("isMeta"):
            c = m.get("content")
            first_text = c if isinstance(c, str) else " ".join(
                x.get("text", "") for x in c or [] if isinstance(x, dict) and x.get("type") == "text")
        u = m.get("usage")
        if e.get("type") != "assistant" or not u or m.get("model") == "<synthetic>":
            continue
        cc = u.get("cache_creation") or {}
        w1h = cc.get("ephemeral_1h_input_tokens", 0)
        write = u.get("cache_creation_input_tokens", 0)
        out[m.get("id")] = {
            "t": e.get("timestamp"), "model": m.get("model"), "input": u.get("input_tokens", 0),
            "write_1h": w1h, "write_5m": max(write - w1h, 0),
            "read": u.get("cache_read_input_tokens", 0), "output": u.get("output_tokens", 0)}
    return list(out.values()), first_text or ""


def size(r):
    return r["input"] + r["write_5m"] + r["write_1h"] + r["read"]


def units(rs):
    return sum(r[k] * w for r in rs for k, w in weights(r["model"]).items())


def seconds(a, b):
    p = lambda r: dt.datetime.fromisoformat(r["t"].replace("Z", "+00:00"))
    return (p(b) - p(a)).total_seconds()


def minutes(rs):
    return seconds(rs[0], rs[-1]) / 60


def measure(path):
    main, text = requests(path)
    if not main:
        return None
    helpers = []
    for f in glob.glob(os.path.join(path[:-6], "subagents", "**", "*.jsonl"), recursive=True):
        helpers += requests(f)[0]
    lane = LANE.search(text[:2000])
    total = lambda k, rs: sum(r[k] for r in rs)
    both = main + helpers
    return {
        "session": os.path.basename(path)[:8], "project": os.path.basename(os.path.dirname(path)),
        "start_time": main[0]["t"], "kind": "lane:" + lane.group(1) if lane else "normal",
        "model": main[0]["model"], "requests": len(main), "helper_requests": len(helpers),
        "start": size(main[0]), "after_5": size(main[min(4, len(main) - 1)]), "end": size(main[-1]),
        "read": total("read", both), "write": total("write_5m", both) + total("write_1h", both),
        "output": total("output", both), "units": round(units(both)), "units_helpers": round(units(helpers)),
        "units_first": round(units(main[:1])), "units_first_10": round(units(main[:10])),
        "units_start_context": round(units([dict(main[0], output=0)])
                                     + size(main[0]) * weights(main[0]["model"])["read"] * (len(main) - 1)),
        "minutes": round(minutes(main), 1), "units_per_minute": round(units(both) / max(minutes(main), 0.5)),
        "units_5_min": round(units([r for r in both if seconds(main[0], r) <= 300])),
    }


def main():
    a = argparse.ArgumentParser()
    a.add_argument("--days", type=float, default=14)
    a.add_argument("--project", default="")
    a.add_argument("--session", default="")
    a.add_argument("--min-requests", type=int, default=5)
    a.add_argument("--json", action="store_true")
    a = a.parse_args()
    since = dt.datetime.now().timestamp() - a.days * 86400
    rows = []
    for f in glob.glob(os.path.join(ROOT, "*", a.session + "*.jsonl")):
        if a.project.lower() in os.path.basename(os.path.dirname(f)).lower() and os.path.getmtime(f) >= since:
            r = measure(f)
            if r and r["requests"] >= a.min_requests:
                rows.append(r)
    rows.sort(key=lambda r: r["start_time"])
    if a.json:
        print(json.dumps(rows, indent=1))
        return
    k = lambda n: f"{n / 1000:,.0f}k"
    print(f"{'session':9}{'kind':12}{'project':34}{'reqs':>5}{'helper':>7}{'start':>7}{'end':>7}{'units':>9}{'helpers':>9}{'first 10':>9}")
    for r in rows:
        print(f"{r['session']:9}{r['kind']:12}{r['project'][-32:]:34}{r['requests']:5}{r['helper_requests']:7}"
              f"{k(r['start']):>7}{k(r['end']):>7}{k(r['units']):>9}{k(r['units_helpers']):>9}{k(r['units_first_10']):>9}")
    print("\nmedian per kind")
    groups = collections.defaultdict(list)
    for r in rows:
        groups[r["kind"]].append(r)
    for kind, g in sorted(groups.items()):
        med = lambda f: st.median(r[f] for r in g)
        print(f"  {kind:12} n={len(g):3}  start {k(med('start')):>5}  first request {k(med('units_first')):>5}  "
              f"first 10 {k(med('units_first_10')):>5}  first 5 min {k(med('units_5_min')):>5}  whole session {k(med('units')):>7}  requests {med('requests'):.0f}")


if __name__ == "__main__":
    main()
