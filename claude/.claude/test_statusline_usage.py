import importlib.util
import re
import sys
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import statusline

spec = importlib.util.spec_from_file_location("statusline_usage", HERE / "statusline-usage.py")
statusline_usage = importlib.util.module_from_spec(spec)
spec.loader.exec_module(statusline_usage)


def screen_line(**percents):
    fields = [statusline.fmt(label, pct) for label, pct in percents.items()]
    line = f"{statusline.DIM}{statusline.SEP}{statusline.R}".join(f" {f} " for f in ["Opus 5.5", *fields])
    return re.sub(r"\033\[[0-9;]*m", "", line)


class StatuslineUsageTest(unittest.TestCase):
    def test_reads_5h_and_7d_from_the_status_line(self):
        self.assertEqual({"5h": "47", "7d": "56"}, statusline_usage.usage([screen_line(ctx=20, **{"5h": 47, "7d": 56})]))

    def test_reads_a_field_at_0_percent(self):
        self.assertEqual({"5h": "0", "7d": "0"}, statusline_usage.usage([screen_line(ctx=20, **{"5h": 0, "7d": 0})]))

    def test_reads_a_missing_5h_field_as_0_percent(self):
        self.assertEqual({"5h": "0", "7d": "31"}, statusline_usage.usage([screen_line(ctx=22, **{"7d": 31})]))

    def test_uses_the_lowest_status_line_on_the_screen(self):
        lines = [screen_line(**{"5h": 10, "7d": 10}), "output", screen_line(**{"5h": 12, "7d": 30})]
        self.assertEqual({"5h": "12", "7d": "30"}, statusline_usage.usage(lines))

    def test_fails_when_no_line_has_5h_or_7d(self):
        with self.assertRaises(SystemExit) as stopped:
            statusline_usage.usage([screen_line(ctx=20), "output"])
        self.assertIn("ステータス行が見つかりません", str(stopped.exception.code))


if __name__ == "__main__":
    unittest.main()
