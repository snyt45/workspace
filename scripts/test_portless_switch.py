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
grep "^$PICK " "$FAKE/fzf_input"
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

    def test_lists_main_and_the_worktrees_of_that_name_only(self) -> None:
        self.routes(route("b.api.localhost"), route("a.api.localhost"), route("a.web.localhost"), route("api.localhost"))
        self.switch("api")
        self.assertEqual(
            self.read("fzf_input").splitlines(),
            ["main  localhost:3000", "a  a.api.localhost", "b  b.api.localhost"],
        )

    def test_picking_a_worktree_aliases_by_hostname_through_the_proxy(self) -> None:
        self.routes(route("a.api.localhost"))
        r = self.switch("api", pick="a")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.read("calls"), "alias api 80 --upstream http://a.api.localhost\n")
        self.assertEqual(r.stdout, "api.localhost -> a.api.localhost\n")

    def test_uses_the_port_of_the_proxy_when_it_is_not_80(self) -> None:
        self.routes(route("a.api.localhost", url="http://a.api.localhost:1355"))
        self.switch("api", pick="a")
        self.assertEqual(self.read("calls"), "alias api 1355 --upstream http://a.api.localhost:1355\n")

    def test_picking_main_aliases_the_port(self) -> None:
        self.switch("api", pick="main")
        self.assertEqual(self.read("calls"), "alias api 3000\n")

    def test_main_port_can_be_given(self) -> None:
        self.switch("api", "8080", pick="main")
        self.assertEqual(self.read("calls"), "alias api 8080\n")

    def header(self) -> str:
        self.switch("api")
        return next(a for a in self.read("fzf_args").splitlines() if a.startswith("--header="))

    def test_header_shows_where_the_name_points_now(self) -> None:
        self.assertEqual(self.header(), "--header=api.localhost -> none")
        self.routes(route("api.localhost", port=3000))
        self.assertEqual(self.header(), "--header=api.localhost -> localhost:3000")
        alias = route("api.localhost", port=80, upstream={"tls": False, "host": "a.api.localhost"})
        self.routes(alias, route("a.api.localhost"))
        self.assertEqual(self.header(), "--header=api.localhost -> a.api.localhost")
        self.routes(alias)
        self.assertEqual(self.header(), "--header=api.localhost -> a.api.localhost (not running)")

    def test_closing_fzf_changes_nothing(self) -> None:
        r = self.switch("api")
        self.assertEqual(r.returncode, 130)
        self.assertEqual(self.read("calls"), "")

    def test_without_a_name_prints_usage(self) -> None:
        r = self.switch()
        self.assertEqual(r.returncode, 2)
        self.assertIn("usage: portless-switch <name>", r.stderr)


if __name__ == "__main__":
    unittest.main()
