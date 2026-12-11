from __future__ import annotations

import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "bin" / "bin" / "portless-switch"
FAKE_PORTLESS = """#!/bin/sh
if [ "$1" = list ]; then cat "$FAKE/routes.json"; else echo "$*" >> "$FAKE/calls"; fi
"""
FAKE_FZF = """#!/bin/sh
printf '%s\\n' "$@" > "$FAKE/fzf_args"
cat > "$FAKE/fzf_input"
[ -n "$PICK" ] || exit 130
grep " $PICK " "$FAKE/fzf_input"
"""


def route(hostname: str, port: int = 4000, url: str | None = None, **extra: object) -> dict:
    return {"hostname": hostname, "port": port, "url": url or f"http://{hostname}", **extra}


class PortlessSwitchTest(unittest.TestCase):
    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.fake = Path(tmp.name)
        for name, text in (("portless", FAKE_PORTLESS), ("fzf", FAKE_FZF)):
            (self.fake / name).write_text(text, encoding="utf-8")
            (self.fake / name).chmod(0o755)
        self.routes()

    def routes(self, *routes: dict) -> None:
        (self.fake / "routes.json").write_text(json.dumps({"routes": list(routes)}), encoding="utf-8")

    def switch(self, *args: str, pick: str = "") -> subprocess.CompletedProcess[str]:
        env = {**os.environ, "PATH": f"{self.fake}{os.pathsep}{os.environ['PATH']}", "FAKE": str(self.fake), "PICK": pick}
        return subprocess.run([sys.executable, str(SCRIPT), *args], env=env, capture_output=True, text=True, check=False)

    def read(self, name: str) -> str:
        path = self.fake / name
        return path.read_text(encoding="utf-8") if path.exists() else ""

    def alias(self, host: str) -> dict:
        return route("api.localhost", port=80, upstream={"tls": False, "host": host})

    def screen(self) -> tuple[list[str], list[str]]:
        self.switch("api")
        args = self.read("fzf_args")
        header = args[args.index("--header=") + len("--header=") :].splitlines()
        return header, self.read("fzf_input").splitlines()

    def test_lists_only_the_worktrees_of_that_name(self) -> None:
        self.routes(route("b.api.localhost"), route("a.api.localhost"), route("a.web.localhost"), route("api.localhost"))
        self.assertEqual(self.screen()[1], ["  a   http://a.api.localhost", "  b   http://b.api.localhost"])

    def test_works_with_a_dotted_name(self) -> None:
        self.routes(route("a.api.toypo.localhost"), route("a.web.toypo.localhost"))
        r = self.switch("api.toypo", pick="a")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.read("calls"), "alias api.toypo 80 --upstream http://a.api.toypo.localhost\n")

    def test_picking_a_worktree_aliases_by_hostname_through_the_proxy(self) -> None:
        self.routes(route("a.api.localhost"))
        r = self.switch("api", pick="a")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.read("calls"), "alias api 80 --upstream http://a.api.localhost\n")
        self.assertEqual(r.stdout, "http://api.localhost -> http://a.api.localhost\n")

    def test_asks_where_to_point_and_marks_nothing_when_the_name_is_new(self) -> None:
        self.routes(route("a.api.localhost"))
        self.assertEqual(self.screen(), (["Point http://api.localhost at:"], ["  a   http://a.api.localhost"]))
        self.assertIn("--prompt=api> \n", self.read("fzf_args"))

    def test_the_current_target_comes_first_and_is_marked(self) -> None:
        self.routes(self.alias("b.api.localhost"), route("a.api.localhost"), route("b.api.localhost"))
        self.assertEqual(
            self.screen()[1],
            ["● b   http://b.api.localhost   now", "  a   http://a.api.localhost"],
        )

    def test_says_where_the_name_points_when_that_is_not_in_the_list(self) -> None:
        self.routes(self.alias("gone.api.localhost"), route("a.api.localhost"))
        self.assertEqual(
            self.screen()[0],
            ["Point http://api.localhost at:", "(now: http://gone.api.localhost, which is not listed)"],
        )

    def test_without_a_running_worktree_says_so_and_changes_nothing(self) -> None:
        r = self.switch("api")
        self.assertEqual(r.returncode, 1)
        self.assertIn("no running worktree of http://api.localhost", r.stderr)
        self.assertEqual(self.read("calls"), "")

    def test_closing_fzf_changes_nothing(self) -> None:
        self.routes(route("a.api.localhost"))
        r = self.switch("api")
        self.assertEqual(r.returncode, 130)
        self.assertEqual(self.read("calls"), "")

    def test_with_wrong_arguments_prints_usage(self) -> None:
        for args in ((), ("api", "3000"), ("--help",)):
            r = self.switch(*args)
            self.assertEqual(r.returncode, 2, args)
            self.assertIn("usage: portless-switch <name>", r.stderr)


if __name__ == "__main__":
    unittest.main()
