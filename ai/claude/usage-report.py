#!/usr/bin/env python3
"""Split the last recorded 5-hour limit of a Claude Code account by session.

Usage: usage-report.py [CONFIG_DIR]   (default: ~/.claude; normally run as `claudex --usage`)

The used percentage is Anthropic's own number, cached by Claude Code in .claude.json.
Anthropic does not publish how tokens count towards it, so the split between sessions is
an estimate: each session's tokens in the window, weighted by API prices.
"""
import json
import os
import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path

WINDOW = timedelta(hours=5)
CACHE_WRITE_5M, CACHE_WRITE_1H = 1.25, 2  # times the input price

# Model prefix: input $/M, output $/M, cache read $/M. The longest matching prefix wins.
# https://platform.claude.com/docs/en/about-claude/pricing.md
# Haiku 5.5 costs 5x more for prompts over 100K tokens; see LONG_PROMPT.
PRICES = {
    "claude-fable-5-2": (8, 40, 0.20),
    "claude-fable-5-1": (10, 50, 0.25),
    "claude-fable-5": (10, 50, 1),
    "claude-opus-5-6": (4, 20, 0.20),
    "claude-opus-5-5": (4, 20, 0.20),
    "claude-opus": (5, 25, 0.50),
    "claude-sonnet-5-6": (2, 10, 0.10),
    "claude-sonnet-5-5": (2, 10, 0.10),
    "claude-sonnet-5": (2, 10, 0.20),
    "claude-sonnet": (3, 15, 0.30),
    "claude-haiku-5-5": (0.10, 0.50, 0.01),
    "claude-haiku": (1, 5, 0.10),
}
LONG_PROMPT = {"claude-haiku-5-5": (100_000, 5)}  # prompt tokens above which price is multiplied
FALLBACK = "claude-opus-5-6"  # price of models missing above; the report names them


class ReportError(Exception):
    pass


def parse_time(text):
    return datetime.fromisoformat(text.replace("Z", "+00:00"))


def state_file(config_dir):
    """The default account keeps .claude.json next to its config dir, the others inside it."""
    if config_dir == Path.home() / ".claude":
        return Path.home() / ".claude.json"
    return config_dir / ".claude.json"


def read_limits(config_dir):
    path = state_file(config_dir)
    try:
        cached = json.loads(path.read_text(encoding="utf-8")).get("cachedUsageUtilization") or {}
    except FileNotFoundError:
        raise ReportError(f"no such file: {path}")
    limits = cached.get("utilization") or {}
    five = limits.get("five_hour") or {}
    if not five.get("resets_at") or five.get("utilization") is None:
        raise ReportError(f"no 5-hour limit recorded in {path}")
    end = parse_time(five["resets_at"])
    return {
        "used": five["utilization"],
        "start": end - WINDOW,
        "end": end,
        "recorded": datetime.fromtimestamp(cached["fetchedAtMs"] / 1000, timezone.utc),
        "week": limits.get("seven_day") or {},
    }


def price_key(model):
    return max((k for k in PRICES if model.startswith(k)), key=len, default=None)


def split_usage(usage):
    """Token counts as [input, 5m cache write, 1h cache write, cache read, output]."""
    hour = (usage.get("cache_creation") or {}).get("ephemeral_1h_input_tokens") or 0
    write = usage.get("cache_creation_input_tokens") or 0
    return [usage.get("input_tokens") or 0, max(0, write - hour), hour,
            usage.get("cache_read_input_tokens") or 0, usage.get("output_tokens") or 0]


def cost(model, tokens):
    key = price_key(model) or FALLBACK
    price_in, price_out, price_read = PRICES[key]
    rates = (price_in, price_in * CACHE_WRITE_5M, price_in * CACHE_WRITE_1H, price_read, price_out)
    limit, factor = LONG_PROMPT.get(key, (float("inf"), 1))
    total = sum(t * r for t, r in zip(tokens, rates)) / 1e6
    return total * factor if sum(tokens[:4]) > limit else total


def entries(path):
    with open(path, encoding="utf-8", errors="replace") as file:
        for line in file:
            try:
                entry = json.loads(line)
            except ValueError:
                continue
            if isinstance(entry, dict):
                yield entry


def read_responses(projects, start):
    """API responses by message id. One response is logged on several lines, and again in
    every fork of its session, so lines are merged instead of summed."""
    found = {}
    for path in sorted(projects.glob("**/*.jsonl")):
        if path.stat().st_mtime < start.timestamp():
            continue
        # <project>/<session>.jsonl, or <project>/<session>/subagents/... for its subagents
        parts = path.relative_to(projects).parts
        if len(parts) < 2:
            continue
        session = projects / parts[0] / (parts[1] if len(parts) > 2 else path.stem)
        for entry in entries(path):
            message = entry.get("message")
            if entry.get("type") != "assistant" or not isinstance(message, dict):
                continue
            if not message.get("usage") or not entry.get("timestamp"):
                continue
            time, tokens = parse_time(entry["timestamp"]), split_usage(message["usage"])
            known = found.setdefault(message.get("id") or entry.get("uuid"), {
                "session": session, "time": time, "tokens": tokens,
                "model": message.get("model") or ""})
            known["time"] = min(known["time"], time)
            known["tokens"] = [max(pair) for pair in zip(known["tokens"], tokens)]
    return [r for r in found.values() if r["model"] != "<synthetic>"]


def describe(session):
    """Title and working directory of a session."""
    title = cwd = None
    transcript = session.parent / (session.name + ".jsonl")
    if transcript.exists():
        for entry in entries(transcript):
            title = entry.get("customTitle") or entry.get("aiTitle") or title
            cwd = cwd or entry.get("cwd")
    home = str(Path.home())
    if cwd and (cwd == home or cwd.startswith(home + os.sep)):
        cwd = "~" + cwd[len(home):]
    return title or session.name, cwd or session.parent.name


def summarize(responses, limits):
    """Rows by cost: (session, share of the window's cost 0..1, tokens)."""
    sessions = {}
    for r in responses:
        if limits["start"] <= r["time"] <= min(limits["recorded"], limits["end"]):
            total = sessions.setdefault(r["session"], [0, 0])
            total[0] += cost(r["model"], r["tokens"])
            total[1] += sum(r["tokens"])
    whole = sum(c for c, _ in sessions.values()) or 1
    return sorted(((s, c / whole, t) for s, (c, t) in sessions.items()), key=lambda row: -row[1])


def local(time):
    return time.astimezone().strftime("%a %d %b %H:%M")


def report(config_dir, now):
    limits = read_limits(config_dir)
    responses = read_responses(config_dir / "projects", limits["start"])
    used, end = limits["used"], limits["end"]
    yield f"5-hour limit: {used:g}% used ({local(limits['start'])} - {local(end)})"
    week = limits["week"]
    if week.get("utilization") is not None and week.get("resets_at"):
        yield f"Weekly limit: {week['utilization']:g}% used (resets {local(parse_time(week['resets_at']))})"
    yield f"Recorded:     {local(limits['recorded'])}"
    yield ""

    rows = summarize(responses, limits)
    if rows:
        yield f"{'LIMIT':>6}  {'SHARE':>6}  {'TOKENS':>7}  SESSION"
        for session, share, tokens in rows:
            title, cwd = describe(session)
            yield f"{share * used:5.1f}%  {share:6.1%}  {tokens / 1e6:6.1f}M  {title} ({cwd})"
        yield ""
        yield "LIMIT is an estimate: tokens weighted by API price. Use of this account outside"
        yield "this config dir (claude.ai, other machines) is not listed and inflates the rows."
    else:
        yield "No sessions logged in this window."

    unknown = sorted({r["model"] for r in responses
                      if r["time"] >= limits["start"] and not price_key(r["model"])})
    if unknown:
        yield f"No price for {', '.join(unknown)}: counted as {FALLBACK}."
    later = sum(sum(r["tokens"]) for r in responses if r["time"] > limits["recorded"])
    if end <= now:
        yield "This window is over. Run /usage in Claude Code to record the current one."
    elif later:
        yield f"{later / 1e6:.1f}M tokens used since are not included. Run /usage in Claude Code to record them."


def main(argv):
    config_dir = Path(argv[0] if argv else "~/.claude").expanduser().absolute()
    try:
        for line in report(config_dir, datetime.now(timezone.utc)):
            print(line)
    except ReportError as error:
        print(f"usage-report: {error}. Run /usage in Claude Code first.", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
