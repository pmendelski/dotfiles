#!/usr/bin/env python3
"""Tests for hooks/limit-resume.py. Run: python3 ai/claude/tests/limit_resume_test.py

The end-to-end tests drive a fake Claude prompt in a private tmux server.
"""
import datetime as dt
import importlib.util
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
import unittest
from unittest import mock
from zoneinfo import ZoneInfo

HOOK = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "hooks", "limit-resume.py")
spec = importlib.util.spec_from_file_location("limit_resume", HOOK)
lr = importlib.util.module_from_spec(spec)
sys.dont_write_bytecode = True
spec.loader.exec_module(lr)

WARSAW = ZoneInfo("Europe/Warsaw")
RULE = "─" * 40


def at(*args):
    return dt.datetime(*args, tzinfo=WARSAW).timestamp()


def limit():
    return {"type": "assistant", "error": "rate_limit", "isApiErrorMessage": True,
            "message": {"content": [{"type": "text", "text": "You've hit your 5-hour limit"}]}}


def human(text):
    return {"type": "user", "origin": {"kind": "human"}, "message": {"content": text}}


def reply():
    return {"type": "assistant", "message": {"content": [{"type": "text", "text": "ok"}]}}


class Enabled(unittest.TestCase):
    def test_off_by_default(self):
        self.assertFalse(lr.is_enabled(None, None))

    def test_on_from_either_place(self):
        self.assertTrue(lr.is_enabled("1", None))
        self.assertTrue(lr.is_enabled(None, "1"))

    def test_zero_in_either_place_wins(self):
        self.assertFalse(lr.is_enabled("0", "1"))
        self.assertFalse(lr.is_enabled("1", "0"))


class ParseReset(unittest.TestCase):
    def parse(self, when, now):
        return lr.parse_reset(f"You've hit your 5-hour limit · resets {when} · out of usage credits", now)

    def test_later_today(self):
        self.assertEqual(self.parse("5:50am (Europe/Warsaw)", at(2026, 12, 25, 3, 16)), at(2026, 12, 25, 5, 50))

    def test_after_midnight(self):
        self.assertEqual(self.parse("1:20am (Europe/Warsaw)", at(2026, 12, 13, 23, 12)), at(2026, 12, 14, 1, 20))

    def test_whole_hour_and_noon(self):
        self.assertEqual(self.parse("8pm (Europe/Warsaw)", at(2026, 11, 22, 16, 39)), at(2026, 11, 22, 20, 0))
        self.assertEqual(self.parse("12:10pm (Europe/Warsaw)", at(2026, 11, 22, 9, 0)), at(2026, 11, 22, 12, 10))

    def test_just_passed_is_not_tomorrow(self):
        self.assertEqual(self.parse("5:50am (Europe/Warsaw)", at(2026, 12, 25, 5, 51)), at(2026, 12, 25, 5, 50))

    def test_date_across_new_year(self):
        self.assertEqual(self.parse("Jan 2 at 4am (Europe/Warsaw)", at(2026, 12, 30, 9, 0)), at(2027, 1, 2, 4, 0))

    def test_no_time_or_unknown_zone(self):
        self.assertIsNone(lr.parse_reset("API Error: Rate limit reached", 0))
        self.assertIsNone(self.parse("5am (Not/AZone)", 0))


class Transcript(unittest.TestCase):
    def test_stopped_at_limit(self):
        self.assertEqual(lr.transcript_state([human("x"), reply(), limit()]), "stopped")

    def test_peer_message_after_limit_is_still_stopped(self):
        peer = {"type": "user", "origin": {"kind": "peer"}, "message": {"content": "hi"}}
        self.assertEqual(lr.transcript_state([limit(), peer]), "stopped")

    def test_reply_or_prompt_after_limit_means_continued(self):
        self.assertEqual(lr.transcript_state([limit(), reply()]), "continued")
        self.assertEqual(lr.transcript_state([limit(), human("go on")]), "continued")

    def test_claude_own_wait(self):
        armed = {"type": "system", "content": "Usage limit reached · set to continue automatically at 6:10am"}
        self.assertEqual(lr.transcript_state([limit(), armed]), "claude-waits")

    def test_gives_up_after_max_resumes_without_a_person(self):
        rows = [human("task")] + [human(lr.MESSAGE), reply(), limit()] * lr.MAX_RESUMES
        self.assertEqual(lr.transcript_state(rows), "capped")
        self.assertEqual(lr.transcript_state(rows + [human("more"), reply(), limit()]), "stopped")


class Prompt(unittest.TestCase):
    def state(self, line, x=2, above=RULE):
        return lr.prompt_is_empty([above, line, RULE, "  footer"], x, 1)

    def test_empty(self):
        self.assertTrue(self.state("\x1b[39m❯\xa0"))

    def test_draft(self):
        self.assertFalse(self.state("❯\xa0I like", 8))
        self.assertFalse(self.state("❯\xa0I like", 2))

    def test_suggestion_is_empty(self):
        self.assertTrue(self.state("❯\xa0\x1b[2mkeep going\x1b[0m"))

    def test_menu_is_not_a_prompt(self):
        self.assertFalse(self.state("❯ 1. Yes", 2, above="Do you want to proceed?"))


FAKE = r'''
import os, sys, tty
vim, out, draft = sys.argv[1] == "vim", sys.argv[2], sys.argv[3]
tty.setraw(0)
text, insert = draft, not vim
while True:
    foot = "  -- INSERT --" if vim and insert else "  auto mode on"
    w = os.get_terminal_size().columns
    sys.stdout.write("\x1b[2J\x1b[H" + "─" * w + "\r\n❯\xa0" + text + "\r\n" + "─" * w + "\r\n" + foot
                     + f"\x1b[2;{len(text) + 3}H")
    sys.stdout.flush()
    for c in os.read(0, 4096).decode():
        if c == "\r":
            open(out, "a").write(text + "\n"); text = ""
        elif c == "\x7f": text = text[:-1]
        elif insert: text += c
        elif c == "i": insert = True
'''


@unittest.skipUnless(shutil.which("tmux"), "needs tmux")
class EndToEnd(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp(prefix="lr")
        self.addCleanup(shutil.rmtree, self.dir, ignore_errors=True)
        self.sock = os.path.join(self.dir, "t")
        self.out = os.path.join(self.dir, "out")
        self.transcript = os.path.join(self.dir, "s.jsonl")
        open(self.out, "w").close()
        env = {k: v for k, v in os.environ.items() if k not in ("TMUX", "TMUX_PANE", lr.ENV)}
        env["CLAUDE_CONFIG_DIR"] = self.dir
        self.env = env
        self.write([human("task"), limit()])

    def write(self, rows):
        with open(self.transcript, "w") as f:
            f.writelines(json.dumps(r) + "\n" for r in rows)

    def start(self, mode="plain", draft="", status="idle"):
        fake = os.path.join(self.dir, "fake.py")
        with open(fake, "w") as f:
            f.write(FAKE)
        tmux = ["tmux", "-S", self.sock, "-f", "/dev/null"]
        pane = subprocess.run(tmux + ["new-session", "-d", "-x", "150", "-y", "20", "-P", "-F", "#{pane_id}",
                                      sys.executable, fake, mode, self.out, draft],
                              env=self.env, check=True, capture_output=True, text=True).stdout.strip()
        self.addCleanup(subprocess.run, tmux + ["kill-server"], capture_output=True)
        os.makedirs(os.path.join(self.dir, "sessions"), exist_ok=True)
        with open(os.path.join(self.dir, "sessions", "1.json"), "w") as f:
            json.dump({"pid": os.getpid(), "sessionId": "s", "status": status, "tmux": f"x:@0.{pane}"}, f)
        with open(os.path.join(self.dir, "settings.json"), "w") as f:
            json.dump({"editorMode": "vim" if mode == "vim" else "normal"}, f)
        self.env.update(TMUX=f"{self.sock},1,0", TMUX_PANE=pane)
        time.sleep(0.7)

    def attempt(self):
        with mock.patch.dict(os.environ, self.env, clear=True):
            result = lr.try_resume("s", self.transcript, self.env["TMUX_PANE"])
        time.sleep(0.3)
        with open(self.out) as f:
            return result, f.read()

    def test_submits_message(self):
        self.start()
        self.assertEqual(self.attempt(), ("resumed", lr.MESSAGE + "\n"))

    def test_submits_from_vim_normal_mode(self):
        self.start("vim")
        self.assertEqual(self.attempt(), ("resumed", lr.MESSAGE + "\n"))

    def test_leaves_a_draft_alone(self):
        self.start(draft="my draft")
        self.assertEqual(self.attempt(), ("retry: prompt is not empty", ""))

    def test_leaves_busy_and_continued_sessions_alone(self):
        self.start(status="busy")
        self.assertEqual(self.attempt(), ("retry: session is busy", ""))
        self.write([limit(), reply()])
        self.assertEqual(self.attempt(), ("continued", ""))

    def test_other_session_in_the_pane(self):
        self.start()
        os.remove(os.path.join(self.dir, "sessions", "1.json"))
        self.assertEqual(self.attempt(), ("session is gone", ""))

    def run_hook(self, **env):
        now = dt.datetime.now(dt.timezone.utc) - dt.timedelta(minutes=2)
        event = {"session_id": "s", "transcript_path": self.transcript, "error": "rate_limit",
                 "last_assistant_message": "You've hit your 5-hour limit · resets "
                 + now.strftime("%I:%M%p").lstrip("0").lower() + " (UTC)"}
        started = time.time()
        subprocess.run([sys.executable, HOOK], input=json.dumps(event), text=True, check=True,
                       env={**self.env, "CLAUDE_LIMIT_RESUME_DELAY": "0", **env})
        self.assertLess(time.time() - started, 3)
        for _ in range(30):
            time.sleep(0.2)
            with open(self.out) as f:
                got = f.read()
            if got:
                break
        return got

    def test_hook_does_nothing_by_default(self):
        self.start()
        self.assertEqual(self.run_hook(), "")

    def test_hook_waits_in_background_and_resumes(self):
        self.start()
        self.assertEqual(self.run_hook(CLAUDE_LIMIT_RESUME="1"), lr.MESSAGE + "\n")


if __name__ == "__main__":
    unittest.main()
