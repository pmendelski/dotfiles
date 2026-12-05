#!/usr/bin/env python3
"""Memory hygiene hook (see "Memory hygiene" in CLAUDE.md).

Memory files: <config>/projects/<project>/memory/*.md. Each needs, in frontmatter:
  certainty: 0-100
  verified:  no | file | cmd | url | test | user-decision
  evidence:  "<what was checked / the user's verbatim words>"   (not needed for "no")
  as_of:     YYYY-MM-DD   (not in the future)
Unverified (verified: no) is capped at certainty 60.
MEMORY.md index lines linking a memory must carry its trust tag, e.g.
  - [Title](file.md) [v95] — hook      (v = verified, u = unverified; number = certainty)
and the tag must match the file.

Events:
  SessionStart                       label this project's legacy memories [u40] (backup kept).
  PreToolUse  Write|Edit|MultiEdit   deny invalid memory files / index lines.
  PostToolUse Write|Edit|MultiEdit   remind Claude when the index tag no longer matches.
  PreToolUse  Bash                   stamp the time.
  PostToolUse(Failure) Bash          check memory files changed since, tell Claude to fix.
Crashes fail open (write allowed) but print a warning so they are visible.
"""
import datetime as dt
import glob
import json
import os
import re
import sys
import tempfile
import time

UNVERIFIED_CAP = 60
KINDS = {"no", "file", "cmd", "url", "test", "user-decision"}
CONFIG_DIRS = {os.path.realpath(os.path.expanduser(d)) for d in
               (os.environ.get("CLAUDE_CONFIG_DIR") or "", "~/.claude", "~/.claude2") if d}
INDEX_LINK = re.compile(r"^\s*[-*]\s*\[[^\]]*\]\(([^)\s]+\.md)\)(.*)$")
TAG = re.compile(r"^\s*\[([vu])(\d{1,3})\]")


# ---------- parsing ----------

def normalize(text):
    return text.lstrip("﻿").replace("\r\n", "\n")


def frontmatter(text):
    m = re.match(r"\A---\n(.*?)\n---(\n|\Z)", normalize(text), re.DOTALL)
    return m.group(1) if m else None


def field(fm, name):
    m = re.search(rf"^[ \t]*{name}:[ \t]*(.*?)[ \t]*$", fm, re.MULTILINE)
    if not m:
        return None
    v = m.group(1)
    if len(v) >= 2 and v[0] == v[-1] and v[0] in "\"'":
        v = v[1:-1]
    return v.strip()


def trust(fm):
    """(letter, certainty) for an index tag, or None if unreadable."""
    c, v = field(fm, "certainty"), field(fm, "verified")
    if not (c and re.fullmatch(r"\d{1,3}", c) and v):
        return None
    return ("u" if v.lower() == "no" else "v"), int(c)


def memory_problems(text):
    fm = frontmatter(text)
    if fm is None:
        return ["no frontmatter: file must start with '---' and the frontmatter must end with '---'"]
    errs = []

    c = field(fm, "certainty")
    if not (c and re.fullmatch(r"\d{1,3}", c) and int(c) <= 100):
        errs.append(f"certainty must be an integer 0-100 (got {c!r})")
        c = None

    v = (field(fm, "verified") or "").lower()
    if v not in KINDS:
        errs.append(f"verified must be one of {sorted(KINDS)} (got {v!r})")
    elif v == "no":
        if c and int(c) > UNVERIFIED_CAP:
            errs.append(f"unverified memory has certainty {c}; cap is {UNVERIFIED_CAP}")
    else:
        ev = field(fm, "evidence")
        if not ev or len(ev) < 3:
            errs.append(f"verified: {v} needs evidence (file:line, command+result, URL, test, "
                        "or the user's verbatim words for user-decision)")

    a = field(fm, "as_of")
    try:
        if dt.date.fromisoformat(a or "") > dt.date.today():
            errs.append(f"as_of {a} is in the future")
    except ValueError:
        errs.append(f"as_of must be a real date YYYY-MM-DD (got {a!r})")
    return errs


def index_problems(text, memdir):
    errs = []
    for line in normalize(text).split("\n"):
        m = INDEX_LINK.match(line)
        if not m:
            continue
        target, rest = m.group(1), m.group(2)
        tag = TAG.match(rest)
        if not tag:
            errs.append(f"index line for {target} needs a trust tag like [v95] or [u45] after the link")
            continue
        path = os.path.join(memdir, target)
        try:
            with open(path, encoding="utf-8", errors="replace") as f:
                fm = frontmatter(f.read())
        except OSError:
            errs.append(f"{target} does not exist: write the memory file before its index line")
            continue
        actual = trust(fm) if fm else None
        if actual and (tag.group(1), int(tag.group(2))) != actual:
            errs.append(f"tag [{tag.group(1)}{tag.group(2)}] for {target} does not match the file "
                        f"([{actual[0]}{actual[1]}])")
    return errs


# ---------- file-tool events ----------

def memory_kind(path):
    """'memory', 'index' or None."""
    real = os.path.realpath(path)
    for cfg in CONFIG_DIRS:
        m = re.fullmatch(re.escape(cfg) + r"/projects/[^/]+/memory/([^/]+)", real)
        if m:
            name = m.group(1)
            if name == "MEMORY.md":
                return "index"
            return "memory" if name.lower().endswith(".md") else None
    return None


def read(path):
    with open(path, encoding="utf-8", errors="replace") as f:
        return f.read()


def resulting_content(tool, inp, path):
    if tool == "Write":
        return inp.get("content", "")
    edits = inp.get("edits") if tool == "MultiEdit" else [inp]
    try:
        text = read(path)
    except OSError:
        return None
    for e in edits or []:
        old, new = e.get("old_string", ""), e.get("new_string", "")
        if old not in text:
            return None  # the tool itself will fail with a clearer error
        text = text.replace(old, new) if e.get("replace_all") else text.replace(old, new, 1)
    return text


def file_pre(tool, inp):
    path = inp.get("file_path", "")
    kind = memory_kind(path)
    if not kind:
        return None
    content = resulting_content(tool, inp, path)
    if content is None:
        return None
    errs = memory_problems(content) if kind == "memory" else index_problems(content, os.path.dirname(path))
    if errs:
        return {"hookSpecificOutput": {
            "hookEventName": "PreToolUse",
            "permissionDecision": "deny",
            "permissionDecisionReason": "Memory hygiene (see CLAUDE.md): " + "; ".join(errs),
        }}
    return None


def file_post(inp):
    """After a memory file changed: is its index tag still right?"""
    path = inp.get("file_path", "")
    if memory_kind(path) != "memory":
        return None
    index = os.path.join(os.path.dirname(path), "MEMORY.md")
    try:
        errs = [e for e in index_problems(read(index), os.path.dirname(path))
                if os.path.basename(path) in e]
    except OSError:
        return None
    if errs:
        return {"hookSpecificOutput": {"hookEventName": "PostToolUse", "additionalContext":
                "Memory hygiene: update MEMORY.md now: " + "; ".join(errs)}}
    return None


# ---------- Bash events ----------

def stamp_path(data):
    key = re.sub(r"[^\w-]", "_", data.get("tool_use_id") or data.get("session_id") or "default")
    return os.path.join(tempfile.gettempdir(), f"memory-guard-{key}.stamp")


def bash_pre(data):
    cutoff = time.time() - 86400  # sweep stamps leaked by interrupted/denied commands
    for old in glob.glob(os.path.join(tempfile.gettempdir(), "memory-guard-*.stamp")):
        try:
            if os.path.getmtime(old) < cutoff:
                os.remove(old)
        except OSError:
            pass
    with open(stamp_path(data), "w"):
        pass


def bash_post(data, event):
    stamp = stamp_path(data)
    try:
        since = os.path.getmtime(stamp)
        os.remove(stamp)
    except OSError:
        return None
    m = re.match(r"(.*/projects/[^/]+)/", data.get("transcript_path") or "")
    memdir = os.path.join(m.group(1), "memory") if m else ""
    if not os.path.isdir(memdir):
        return None
    errs, index_changed = [], False
    for name in sorted(os.listdir(memdir)):
        path = os.path.join(memdir, name)
        try:
            if not name.lower().endswith(".md") or os.path.getmtime(path) < since:
                continue
            if name == "MEMORY.md":
                index_changed = True
                continue
            errs += [f"{name}: {e}" for e in memory_problems(read(path))]
        except OSError:
            continue
    if index_changed:
        try:
            errs += [f"MEMORY.md: {e}" for e in index_problems(read(os.path.join(memdir, "MEMORY.md")), memdir)]
        except OSError:
            pass
    if not errs:
        return None
    msg = ("Memory hygiene (see CLAUDE.md): a shell command left invalid memory files. "
           "Fix them now with Edit or delete them: " + "; ".join(errs))
    if event == "PostToolUse":
        return {"decision": "block", "reason": msg}
    return {"hookSpecificOutput": {"hookEventName": event, "additionalContext": msg}}


# ---------- SessionStart: migrate legacy memories ----------

LEGACY = "  certainty: 40\n  verified: no\n  as_of: {date}\n"


def project_memdir(data):
    m = re.match(r"(.*/projects/[^/]+)/", data.get("transcript_path") or "")
    if m:
        return os.path.join(m.group(1), "memory")
    cwd, cfg = data.get("cwd"), os.environ.get("CLAUDE_CONFIG_DIR")
    if cwd and cfg:
        return os.path.join(cfg, "projects", re.sub(r"[^A-Za-z0-9]", "-", cwd), "memory")
    return ""


def migrate_file(text, date):
    """Add unverified trust fields to a memory that has none. None if nothing to do."""
    text = normalize(text)
    fm = frontmatter(text)
    if fm is not None and any(field(fm, k) is not None for k in ("certainty", "verified", "as_of")):
        return None  # already (partly) migrated: leave it to the Write/Edit check
    fields = LEGACY.format(date=date)
    if fm is None:
        return "---\nmetadata:\n" + fields + "---\n" + text
    if re.search(r"^metadata:[ \t]*$", fm, re.MULTILINE):
        new_fm = re.sub(r"^metadata:[ \t]*$", lambda m: m.group(0) + "\n" + fields.rstrip("\n"),
                        fm, count=1, flags=re.MULTILINE)
    else:
        new_fm = fm + "\nmetadata:\n" + fields.rstrip("\n")
    return text.replace(fm, new_fm, 1)


def migrate_index(text, memdir):
    out, changed = [], False
    for line in normalize(text).split("\n"):
        m = INDEX_LINK.match(line)
        if m and not TAG.match(m.group(2)):
            tag = "[u40]"
            try:
                fm = frontmatter(read(os.path.join(memdir, m.group(1))))
                t = trust(fm) if fm else None
                if t:
                    tag = f"[{t[0]}{t[1]}]"
            except OSError:
                pass
            cut = m.start(2)
            line = line[:cut] + " " + tag + line[cut:]
            changed = True
        out.append(line)
    return "\n".join(out) if changed else None


def session_start(data):
    memdir = project_memdir(data)
    if not os.path.isdir(memdir):
        return None
    backup = os.path.join(memdir, ".pre-trust-backup")
    files = 0
    for name in sorted(os.listdir(memdir)):
        path = os.path.join(memdir, name)
        if not name.lower().endswith(".md") or not os.path.isfile(path):
            continue
        try:
            old = read(path)
            if name == "MEMORY.md":
                new = migrate_index(old, memdir)
            else:
                date = dt.date.fromtimestamp(os.path.getmtime(path)).isoformat()
                new = migrate_file(old, date)
            if new is None:
                continue
            os.makedirs(backup, exist_ok=True)
            if not os.path.exists(os.path.join(backup, name)):
                with open(os.path.join(backup, name), "w", encoding="utf-8") as f:
                    f.write(old)
            with open(path, "w", encoding="utf-8") as f:
                f.write(new)
            files += name != "MEMORY.md"
        except OSError:
            continue
    if not files:
        return None
    return {
        "systemMessage": f"Memory hygiene: labeled {files} legacy memories in this project as "
                         f"unverified [u40] (originals in memory/.pre-trust-backup/).",
        "hookSpecificOutput": {"hookEventName": "SessionStart", "additionalContext":
            f"Memory hygiene: {files} memories in this project predate trust labels and were just "
            "labeled unverified [u40]. If the memory index above shows lines without a [vNN]/[uNN] "
            "tag, treat them as [u40]. Upgrade a memory only with evidence, when it matters."},
    }


# ---------- entry ----------

def main():
    data = json.load(sys.stdin)
    tool, inp = data.get("tool_name"), data.get("tool_input") or {}
    event = data.get("hook_event_name", "PreToolUse")
    if event == "SessionStart":
        out = session_start(data)
    elif tool == "Bash":
        out = bash_pre(data) if event == "PreToolUse" else bash_post(data, event)
    elif tool in ("Write", "Edit", "MultiEdit"):
        out = file_pre(tool, inp) if event == "PreToolUse" else file_post(inp)
    else:
        out = None
    if out:
        print(json.dumps(out))


if __name__ == "__main__":
    try:
        main()
    except Exception as e:  # fail open, but loudly
        print(f"memory-guard crashed ({type(e).__name__}: {e}); memory write NOT checked", file=sys.stderr)
        sys.exit(1)
