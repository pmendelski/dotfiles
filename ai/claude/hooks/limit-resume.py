#!/usr/bin/env python3
"""Continue a Claude Code session in tmux after its usage limit resets (StopFailure hook).

Claude Code does this itself, except in Remote Control sessions:
https://code.claude.com/docs/en/interactive-mode#start-a-wait-yourself

Off by default. Setup and off switch: ../readme.md (Continue after a usage limit).

The hook starts one detached waiter per stopped session. After the reset the waiter types
MESSAGE into the session's pane, unless the session moved on, Claude Code waits by itself,
or the prompt holds a draft or a menu. Log: <config>/cache/limit-resume/log
"""
import datetime as dt
import json
import os
import random
import re
import subprocess
import sys
import time
from zoneinfo import ZoneInfo

ENV = "CLAUDE_LIMIT_RESUME"
MESSAGE = "The usage limit has reset. Continue where you stopped; do not repeat finished work."
MAX_RESUMES = 3          # in a row without a prompt from a person, like Claude Code's own wait
MAX_WAIT = 24 * 3600     # ignore resets further away, like Claude Code's own wait
RETRY_FOR = 3600         # keep trying this long after the reset while the pane is not ready
POLL = 30                # short sleeps on the wall clock, so a suspended laptop wakes up on time
JUST_PASSED = 600        # a clock time this far in the past is today's reset, not tomorrow's

RESET = re.compile(r"resets (?:([A-Z][a-z]{2}) (\d{1,2}) at )?(\d{1,2})(?::(\d{2}))?(am|pm) \(([^)]+)\)")
MONTHS = "Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec".split()
SGR = re.compile(r"\x1b\[([\d;:]*)m")


def config_dir():
    return os.environ.get("CLAUDE_CONFIG_DIR") or os.path.expanduser("~/.claude")


def state_dir():
    return os.path.join(config_dir(), "cache", "limit-resume")


def log(session, text):
    os.makedirs(state_dir(), exist_ok=True)
    with open(os.path.join(state_dir(), "log"), "a") as f:
        f.write(f"{dt.datetime.now():%Y-%m-%d %H:%M:%S} {session[:8]} {text}\n")


def tmux(*args):
    done = subprocess.run(["tmux", *args], capture_output=True, text=True, timeout=10)
    return done.stdout if done.returncode == 0 else ""


# ---------- decisions ----------

def is_enabled(own, shared):
    values = [v for v in (own, shared) if v]
    return bool(values) and "0" not in values


def enabled():
    """The session's environment, plus tmux's global one: it also reaches running sessions."""
    shared = tmux("show-environment", "-g", ENV).strip().partition("=")[2]
    return is_enabled(os.environ.get(ENV), shared)


def parse_reset(text, now):
    m = RESET.search(text)
    if not m:
        return None
    month, day, hour, minute, half, zone = m.groups()
    try:
        today = dt.datetime.fromtimestamp(now, ZoneInfo(zone))
        reset = today.replace(hour=int(hour) % 12 + (12 if half == "pm" else 0),
                              minute=int(minute or 0), second=0, microsecond=0)
        if month:
            reset = reset.replace(month=MONTHS.index(month) + 1, day=int(day))
            if reset < today - dt.timedelta(days=1):
                reset = reset.replace(year=reset.year + 1)
        elif reset.timestamp() < now - JUST_PASSED:
            reset += dt.timedelta(days=1)
    except (ValueError, OSError, KeyError):
        return None
    return reset.timestamp()


def is_limit(row):
    return row.get("error") == "rate_limit" and bool(row.get("isApiErrorMessage"))


def is_human(row):
    return row.get("type") == "user" and (row.get("origin") or {}).get("kind") == "human"


def text_of(row):
    content = (row.get("message") or {}).get("content")
    if isinstance(content, list):
        return "".join(part.get("text", "") for part in content if isinstance(part, dict))
    return content or ""


def transcript_state(rows):
    last = max((i for i, row in enumerate(rows) if is_limit(row)), default=None)
    if last is None:
        return "continued"
    for row in rows[last + 1:]:
        if row.get("type") == "assistant" or is_human(row):
            return "continued"
        if row.get("type") == "system" and "set to continue automatically" in str(row.get("content")):
            return "claude-waits"
    recent = [text_of(row).strip() for row in rows if is_human(row)][-MAX_RESUMES:]
    return "capped" if recent == [MESSAGE] * MAX_RESUMES else "stopped"


def read_transcript(path):
    rows = []
    with open(path, errors="replace") as f:
        for line in f:
            if '"assistant"' in line or '"human"' in line or '"system"' in line:
                try:
                    rows.append(json.loads(line))
                except ValueError:
                    pass  # half-written last line
    return rows


# ---------- pane ----------

def plain(line):
    return SGR.sub("", line).replace("\xa0", " ").rstrip()


def without_suggestion(line):
    """Drop dim text: Claude Code's suggested prompt, not something the user typed."""
    out, dim = "", False
    for i, part in enumerate(SGR.split(line)):
        if i % 2:
            codes = part.split(";")
            if codes[0] in ("", "0", "22"):
                dim = False
            if "2" in codes and codes[0] not in ("38", "48"):
                dim = True
        elif not dim:
            out += part
    return plain(out)


def prompt_is_empty(lines, x, y):
    """The cursor is in an empty prompt box: a rule, then a bare prompt sign."""
    return (0 < y < len(lines) and x == 2 and plain(lines[y - 1]).startswith("─")
            and without_suggestion(lines[y]) == "❯")


def screen(pane):
    x, y = tmux("display-message", "-p", "-t", pane, "#{cursor_x} #{cursor_y}").split()
    return tmux("capture-pane", "-p", "-e", "-t", pane).split("\n"), int(x), int(y)


def prompt_text(lines):
    """Text in the last prompt box, without whitespace (it may wrap)."""
    rows = [plain(line) for line in lines]
    for i in range(len(rows) - 1, 0, -1):
        if rows[i].startswith("❯") and rows[i - 1].startswith("─"):
            box = [rows[i][1:]]
            for row in rows[i + 1:]:
                if row.startswith("─"):
                    break
                box.append(row)
            return re.sub(r"\s", "", "".join(box))
    return None


def type_message(pane, vim):
    """Type MESSAGE and return True once the prompt shows exactly that. Enter is not pressed."""
    def send(*keys):
        tmux("send-keys", "-t", pane, *keys)
        time.sleep(0.4)

    lines, _, _ = screen(pane)
    if vim and not any("-- INSERT --" in line for line in lines[-6:]):
        send("i")
        if prompt_text(screen(pane)[0]) == "i":  # was in insert mode after all
            send("BSpace")
    send("-l", MESSAGE)
    if prompt_text(screen(pane)[0]) == re.sub(r"\s", "", MESSAGE):
        return True
    send("-N", str(len(MESSAGE)), "BSpace")
    return False


def session_record(session, pane):
    folder = os.path.join(config_dir(), "sessions")
    for name in os.listdir(folder) if os.path.isdir(folder) else []:
        if not name.endswith(".json"):
            continue
        try:
            with open(os.path.join(folder, name)) as f:
                record = json.load(f)
            if record.get("sessionId") == session and str(record.get("tmux", "")).endswith("." + pane):
                os.kill(record["pid"], 0)
                return record
        except (OSError, ValueError, KeyError):
            continue
    return None


def uses_vim():
    try:
        with open(os.path.join(config_dir(), "settings.json")) as f:
            return json.load(f).get("editorMode") == "vim"
    except (OSError, ValueError):
        return False


def try_resume(session, transcript, pane):
    """One attempt. Results starting with "retry" may work later; all others are final."""
    record = session_record(session, pane)
    if not record:
        return "session is gone"
    state = transcript_state(read_transcript(transcript))
    if state != "stopped":
        return state
    if record.get("status") in ("busy", "waiting"):
        return f"retry: session is {record['status']}"
    if tmux("display-message", "-p", "-t", pane, "#{pane_in_mode}").strip() != "0":
        return "retry: pane is in copy mode"
    if not prompt_is_empty(*screen(pane)):
        return "retry: prompt is not empty"
    if not type_message(pane, uses_vim()):
        return "could not type into the prompt"
    tmux("send-keys", "-t", pane, "Enter")
    return "resumed"


# ---------- processes ----------

def wait(session, transcript, pane, reset):
    """Detached waiter. A newer limit in the same session replaces it (owner file)."""
    owner = os.path.join(state_dir(), session)
    with open(owner, "w") as f:
        f.write(str(os.getpid()))

    def replaced():
        try:
            with open(owner) as f:
                return f.read() != str(os.getpid())
        except OSError:
            return True

    # Spread out, so that many sessions do not all start in the same second
    delay = os.environ.get(ENV + "_DELAY")
    start = reset + (float(delay) if delay else random.uniform(60, 120))
    while time.time() < start:
        time.sleep(max(0, min(POLL, start - time.time())))
        if replaced():
            return
    give_up = time.time() + RETRY_FOR
    while True:
        if replaced():
            return
        result = try_resume(session, transcript, pane) if enabled() else "turned off"
        if not result.startswith("retry") or time.time() > give_up:
            break
        time.sleep(POLL)
    log(session, result)
    os.remove(owner)
    if result.startswith(("retry", "could not", "capped")):
        reason = "stopped after repeated limits" if result == "capped" else result.replace("retry: ", "")
        subprocess.run([os.path.expanduser("~/.dotfiles/ai/notify.sh"), "notification",
                        f"Not continued after the limit reset: {reason}", session],
                       stdout=subprocess.DEVNULL, check=False)


def hook():
    event = json.load(sys.stdin)
    pane = os.environ.get("TMUX_PANE")
    if event.get("error") != "rate_limit" or event.get("agent_id") or not pane or not enabled():
        return
    session, now = event["session_id"], time.time()
    reset = parse_reset(event.get("last_assistant_message") or "", now)
    if reset is None or reset - now > MAX_WAIT:
        log(session, "not waiting: no reset time within a day")
        return
    log(session, f"waiting for {dt.datetime.fromtimestamp(reset):%Y-%m-%d %H:%M}")
    with open(os.path.join(state_dir(), "log"), "a") as errors:
        subprocess.Popen([sys.executable, os.path.abspath(__file__), "--wait",
                          session, event["transcript_path"], pane, str(reset)],
                         stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=errors,
                         start_new_session=True)


if __name__ == "__main__":
    if sys.argv[1:2] == ["--wait"]:
        wait(*sys.argv[2:5], float(sys.argv[5]))
    elif os.environ.get("TMUX_PANE"):
        try:
            hook()
        except FileNotFoundError:
            pass  # no tmux on this machine
