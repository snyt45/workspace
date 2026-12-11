from __future__ import annotations

import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

HC_BG = Path(__file__).resolve().parent.parent / "bin" / "bin" / "hc-bg"


class HcBgTest(unittest.TestCase):
    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        self.fakes = self.root / "bin"
        self.fakes.mkdir()
        self.project = self.root / "Feat-Foo_bar"
        (self.project / "apps" / "web").mkdir(parents=True)
        subprocess.run(["git", "init", "-q"], cwd=self.project, check=True)
        self.calls = self.root / "calls"

    def fake(self, name: str, script: str) -> None:
        (self.fakes / name).write_text(f"#!/bin/sh\n{script}\n", encoding="utf-8")
        (self.fakes / name).chmod(0o755)

    def hc_bg(self, *args: str, cwd: Path | None = None) -> subprocess.CompletedProcess[str]:
        env = {**os.environ, "PATH": f"{self.fakes}{os.pathsep}{os.environ['PATH']}"}
        return subprocess.run(
            ["sh", str(HC_BG), *args], cwd=cwd or self.project, env=env, capture_output=True, text=True, check=False
        )

    def recorded(self) -> list[str]:
        return self.calls.read_text(encoding="utf-8").splitlines()

    def test_start_names_and_labels_the_terminal_after_the_project_and_prints_the_name(self) -> None:
        self.fake("hc", f"""echo "$*" >> '{self.calls}'""")
        r = self.hc_bg("start", "web", "yarn", "start")
        self.assertEqual(r.stdout, "feat-foo-bar-web\n", r.stderr)
        self.assertEqual(
            self.recorded(),
            [
                f"run --bg --json --no-parent --name feat-foo-bar-web --cwd {self.project}"
                f" --label hc-bg={self.project} -- yarn start"
            ],
        )

    def test_a_subfolder_keeps_the_name_and_label_of_the_project_and_runs_there(self) -> None:
        self.fake("hc", f"""echo "$*" >> '{self.calls}'""")
        subfolder = self.project / "apps" / "web"
        self.assertEqual(self.hc_bg("start", "web", "vite", cwd=subfolder).stdout, "feat-foo-bar-web\n")
        self.assertIn(f"--cwd {subfolder} --label hc-bg={self.project} ", self.recorded()[0])

    def test_outside_git_the_current_folder_is_the_project(self) -> None:
        self.fake("hc", f"""echo "$*" >> '{self.calls}'""")
        plain = self.root / "plain"
        plain.mkdir()
        self.assertEqual(self.hc_bg("start", "web", "x", cwd=plain).stdout, "plain-web\n")
        self.assertIn(f"--label hc-bg={plain} ", self.recorded()[0])

    def test_a_long_folder_name_is_shortened_to_fit_a_terminal_name(self) -> None:
        self.fake("hc", ":")
        long = self.root / "feat-code-scan-diagnostics-again"
        long.mkdir()
        r = self.hc_bg("start", "sidekiq", "x", cwd=long)
        self.assertEqual(r.stdout, "feat-code-scan-diagnosti-sidekiq\n", r.stderr)
        self.assertEqual(len(r.stdout.strip()), 32)

    def test_start_fails_when_the_terminal_cannot_be_opened(self) -> None:
        self.fake("hc", "exit 1")
        self.assertEqual(self.hc_bg("start", "web", "yarn").returncode, 1)

    def test_stop_kills_the_terminals_with_the_label_of_the_project(self) -> None:
        listed = '{"terminals": [{"address": "t1"}, {"address": "t2"}]}'
        self.fake("hc", f"""echo "$*" >> '{self.calls}'; if [ "$1" = ls ]; then echo '{listed}'; fi""")
        r = self.hc_bg("stop", cwd=self.project / "apps")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.recorded(), [f"ls --json --label hc-bg={self.project}", "kill t1", "kill t2"])

    def fake_hc_with_terminals(self, *terminals: dict) -> None:
        listed = {"terminals": [{"address": t["address"], "name": t["name"]} for t in terminals]}
        (self.root / "listed.json").write_text(json.dumps(listed), encoding="utf-8")
        for terminal in terminals:
            (self.root / f"{terminal['address']}.json").write_text(json.dumps(terminal), encoding="utf-8")
        self.fake(
            "hc",
            f"""case "$1" in
ls) cat '{self.root}/listed.json' ;;
get) cat '{self.root}'/"$2".json ;;
*) for a in "$@"; do printf '[%s]' "$a"; done >> '{self.calls}'; echo >> '{self.calls}' ;;
esac""",
        )

    def terminal(self, address: str, state: str, created_ms: int, *argv: str) -> dict:
        return {
            "address": address,
            "name": "feat-foo-bar-web",
            "state": state,
            "created_ms": created_ms,
            "argv": list(argv),
            "cwd": str(self.project / "apps" / "web"),
            "labels": {"hc-bg": str(self.project)},
        }

    def started_again(self, *argv: str) -> str:
        words = ["run", "--bg", "--json", "--no-parent", "--name", "feat-foo-bar-web"]
        words += ["--label", f"hc-bg={self.project}", "--cwd", str(self.project / "apps" / "web"), "--", *argv]
        return "".join(f"[{w}]" for w in words)

    def test_restart_kills_a_running_terminal_and_runs_the_same_command_again(self) -> None:
        argv = ("env", "HOSTS=.a,.b", "sh", "-c", "echo 'it works' $PORT")
        self.fake_hc_with_terminals(self.terminal("t2", "live", 2, *argv))
        r = self.hc_bg("restart", "web")
        self.assertEqual(r.stdout, "feat-foo-bar-web\n", r.stderr)
        self.assertEqual(self.recorded(), ["[kill][t2]", self.started_again(*argv)])

    def test_restart_starts_the_newest_exited_terminal_without_killing(self) -> None:
        self.fake_hc_with_terminals(
            self.terminal("tz", "finished", 1, "old"), self.terminal("t10", "finished", 2, "new")
        )
        r = self.hc_bg("restart", "web")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.recorded(), [self.started_again("new")])

    def test_restart_fails_when_hc_has_no_such_terminal(self) -> None:
        self.fake_hc_with_terminals()
        r = self.hc_bg("restart", "web")
        self.assertEqual(r.returncode, 1)
        self.assertIn("nothing to restart", r.stderr)
        self.assertFalse(self.calls.exists())

    def test_wait_continues_when_the_url_answers(self) -> None:
        self.fake("curl", f"""echo "$*" >> '{self.calls}'""")
        self.assertEqual(self.hc_bg("wait", "http://localhost:22000", "t9").returncode, 0)
        self.assertEqual(self.recorded(), ["-sf -o /dev/null --max-time 30 http://localhost:22000"])

    def test_wait_fails_with_the_terminal_output_when_the_url_never_answers(self) -> None:
        self.fake("curl", "exit 7")
        self.fake("sleep", ":")
        self.fake("hc", "echo Failed to start proxy.")
        r = self.hc_bg("wait", "http://localhost:22000", "t9")
        self.assertEqual(r.returncode, 1)
        self.assertIn("no answer at http://localhost:22000", r.stderr)
        self.assertIn("Failed to start proxy.", r.stderr)

    def test_wrong_arguments_print_usage(self) -> None:
        for args in ((), ("start",), ("start", "web"), ("wait", "url"), ("restart",), ("nonsense",)):
            r = self.hc_bg(*args)
            self.assertEqual(r.returncode, 1, args)
            self.assertNotEqual(r.stderr.strip(), "", args)


if __name__ == "__main__":
    unittest.main()
