#!/usr/bin/env python3
"""Tests for usage-report.py. Run: python3 ai/claude/tests/usage_report_test.py"""
import importlib.util
import json
import os
import sys
import tempfile
import unittest
from datetime import datetime, timezone
from pathlib import Path
from unittest import mock

SCRIPT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "usage-report.py")
spec = importlib.util.spec_from_file_location("usage_report", SCRIPT)
ur = importlib.util.module_from_spec(spec)
sys.dont_write_bytecode = True
spec.loader.exec_module(ur)

OPUS = "claude-opus-5-6"


def at(hour, minute=0):
    return datetime(2030, 1, 1, hour, minute, tzinfo=timezone.utc)


def response(mid, time, output, model=OPUS):
    return {"type": "assistant", "timestamp": time.isoformat().replace("+00:00", "Z"),
            "message": {"id": mid, "model": model, "usage": {"output_tokens": output}}}


class Report(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        patch = mock.patch.object(ur.Path, "home", return_value=self.home)
        patch.start()
        self.addCleanup(patch.stop)
        self.config = self.home / ".claude2"
        self.write_state(self.config / ".claude.json")

    def write_state(self, path, used=60):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps({"cachedUsageUtilization": {
            "fetchedAtMs": at(12).timestamp() * 1000,
            "utilization": {"five_hour": {"utilization": used, "resets_at": at(15).isoformat()},
                            "seven_day": {"utilization": 7, "resets_at": at(20).isoformat()}}}}))

    def log(self, name, *lines, config=None):
        path = (config or self.config) / "projects" / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("".join(json.dumps(line) + "\n" for line in lines) + "broken\n")
        os.utime(path, (at(13).timestamp(),) * 2)

    def run_report(self, config=None, now=at(13)):
        return "\n".join(ur.report(config or self.config, now))

    def test_splits_used_percentage_and_counts_subagents(self):
        self.log("p/a.jsonl", {"aiTitle": "Alpha"}, response("1", at(11), 100))
        self.log("p/a/subagents/x.jsonl", response("2", at(11), 200))
        self.log("p/b.jsonl", {"aiTitle": "Beta"}, response("3", at(11), 100))
        text = self.run_report()
        self.assertRegex(text, r"45\.0%\s+75\.0%.*Alpha")
        self.assertRegex(text, r"15\.0%\s+25\.0%.*Beta")

    def test_merges_repeated_lines_of_one_response(self):
        self.log("p/a.jsonl", response("1", at(11), 10), response("1", at(11), 100))
        self.log("p/b.jsonl", response("2", at(11), 100))
        self.assertEqual(self.run_report().count(" 50.0%"), 2)

    def test_skips_usage_outside_the_recorded_window(self):
        self.log("p/a.jsonl", response("1", at(9), 5), response("2", at(11), 100))
        self.log("p/session-after.jsonl", response("3", at(12, 30), 2_000_000))
        text = self.run_report()
        self.assertRegex(text, r"60\.0%\s+100\.0%")
        self.assertNotIn("session-after", text)
        self.assertIn("2.0M tokens used since", text)

    def test_says_when_window_is_over(self):
        self.assertIn("window is over", self.run_report(now=at(16)))

    def test_default_account_state_is_next_to_its_dir(self):
        self.write_state(self.home / ".claude.json", used=42)
        config = self.home / ".claude"
        self.log("p/a.jsonl", response("1", at(11), 100), config=config)
        self.assertIn("42% used", self.run_report(config))

    def test_names_models_without_a_price(self):
        self.log("p/a.jsonl", response("1", at(11), 100, model="claude-new-9"))
        self.assertIn("No price for claude-new-9", self.run_report())

    def test_missing_account_is_an_error(self):
        with self.assertRaises(ur.ReportError):
            self.run_report(self.home / ".claude9")


class Cost(unittest.TestCase):
    def test_each_token_type_has_its_price(self):
        million = 1_000_000
        costs = [ur.cost(OPUS, [million * (i == j) for j in range(5)]) for i in range(5)]
        self.assertEqual(costs, [4, 5, 8, 0.20, 20])

    def test_dated_and_older_models_match_by_prefix(self):
        self.assertEqual(ur.price_key("claude-haiku-4-5-20251001"), "claude-haiku")
        self.assertEqual(ur.price_key("claude-opus-5-6"), OPUS)

    def test_long_haiku_prompts_cost_more(self):
        self.assertAlmostEqual(ur.cost("claude-haiku-5-5", [200_000, 0, 0, 0, 0]), 0.1)


if __name__ == "__main__":
    unittest.main()
