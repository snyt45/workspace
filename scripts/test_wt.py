from __future__ import annotations

import json
import os
import pty
import subprocess
import tempfile
import unittest
from pathlib import Path

DOTFILES = Path(__file__).resolve().parent.parent
WT = DOTFILES / "bin" / "bin" / "wt"
WT_BG = DOTFILES / "bin" / "bin" / "wt-bg"
WT_ZSH = DOTFILES / "zsh" / ".zshrc.d" / "wt.zsh"
TOYPO_API_RECIPE = DOTFILES / "wt" / "work" / "toypo-api" / ".wt.sh"
GIT_ENV = {
    "GIT_AUTHOR_NAME": "t",
    "GIT_AUTHOR_EMAIL": "t@example.com",
    "GIT_COMMITTER_NAME": "t",
    "GIT_COMMITTER_EMAIL": "t@example.com",
}


class WtTest(unittest.TestCase):
    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        self.main = self.root / "repo"
        self.main.mkdir()
        self.worktrees = self.root / "worktrees"
        on_path = self.root / "bin"
        on_path.mkdir()
        (on_path / "wt").symlink_to(WT)
        (on_path / "wt-bg").symlink_to(WT_BG)
        path = f"{on_path}{os.pathsep}{os.environ['PATH']}"
        self.env = {**os.environ, **GIT_ENV, "PATH": path}
        self.git("init", "-q", "-b", "main")
        self.git("commit", "-q", "--allow-empty", "-m", "first")

    def git(self, *args: str, cwd: Path | None = None) -> str:
        r = subprocess.run(
            ["git", *args], cwd=cwd or self.main, env=self.env, capture_output=True, text=True, check=True
        )
        return r.stdout

    def wt(self, *args: str, cwd: Path | None = None) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            ["sh", str(WT), *args], cwd=cwd or self.main, env=self.env, capture_output=True, text=True, check=False
        )

    def wt_bg(self, *args: str, cwd: Path | None = None) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            ["sh", str(WT_BG), *args], cwd=cwd or self.main, env=self.env, capture_output=True, text=True, check=False
        )

    def recipe(self, text: str) -> None:
        (self.main / ".wt.sh").write_text(text, encoding="utf-8")

    def folder(self, name: str) -> Path:
        return self.worktrees / "repo" / name

    def test_new_creates_a_worktree_and_returns_branch_and_path_as_json(self) -> None:
        r = self.wt("new", "feat/x")
        self.assertEqual(r.returncode, 0, r.stderr)
        info = json.loads(r.stdout)
        self.assertEqual(info, {"branch": "feat/x", "path": str(self.folder("feat-x"))})
        self.assertTrue(self.folder("feat-x").is_dir())

    def test_setup_can_add_keys_to_the_json(self) -> None:
        self.recipe('wt_setup() { echo installing; echo "wt-info: url=http://localhost:3000"; }\n')
        info = json.loads(self.wt("new", "feat/x").stdout)
        self.assertEqual(info["url"], "http://localhost:3000")
        self.assertEqual(json.loads(self.wt("ls").stdout), [info])

    def test_ls_lists_worktrees_and_path_finds_them(self) -> None:
        self.wt("new", "feat/x")
        listed = json.loads(self.wt("ls").stdout)
        self.assertEqual([w["branch"] for w in listed], ["feat/x"])
        self.assertEqual(self.wt("path", "feat/x").stdout.strip(), str(self.folder("feat-x")))

    def test_path_of_the_branch_open_in_main_is_the_main_checkout(self) -> None:
        self.assertEqual(self.wt("path", "main").stdout.strip(), str(self.main))

    def test_main_is_the_main_checkout_from_anywhere_in_the_repository(self) -> None:
        self.wt("new", "feat/x")
        for cwd in (self.main, self.folder("feat-x")):
            self.assertEqual(self.wt("main", cwd=cwd).stdout, f"{self.main}\n")

    def test_works_from_inside_a_worktree(self) -> None:
        self.wt("new", "feat/x")
        r = self.wt("ls", cwd=self.folder("feat-x"))
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual([w["branch"] for w in json.loads(r.stdout)], ["feat/x"])

    def test_rm_removes_the_worktree_and_a_branch_with_nothing_to_lose(self) -> None:
        self.wt("new", "feat/x")
        r = self.wt("rm", "feat/x")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertFalse(self.folder("feat-x").exists())
        self.assertEqual(self.git("branch", "--list", "feat/x"), "")

    def test_rm_keeps_a_branch_that_has_commits_nowhere_else(self) -> None:
        self.wt("new", "feat/x")
        self.git("commit", "-q", "--allow-empty", "-m", "only here", cwd=self.folder("feat-x"))
        r = self.wt("rm", "feat/x")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("kept branch feat/x", r.stderr)
        self.assertIn("feat/x", self.git("branch", "--list", "feat/x"))

    def test_teardown_runs_before_removal(self) -> None:
        marker = self.root / "torn-down"
        self.recipe(f'wt_teardown() {{ git branch --show-current > "{marker}"; }}\n')
        self.wt("new", "feat/x")
        self.assertEqual(self.wt("rm", "feat/x").returncode, 0)
        self.assertEqual(marker.read_text(encoding="utf-8").strip(), "feat/x")

    def test_copy_from_main_in_a_recipe_brings_files_and_folders_to_the_same_place(self) -> None:
        for name in (".env", "apps/web/.env.local", "vendor/lib/a", ".claude/local"):
            (self.main / name).parent.mkdir(parents=True, exist_ok=True)
            (self.main / name).write_text(name, encoding="utf-8")
        (self.main / ".claude" / "tracked").write_text("t", encoding="utf-8")
        self.git("add", ".claude/tracked")
        self.git("commit", "-q", "-m", "tracked")
        self.recipe("wt_setup() { wt copy-from-main .env apps/web/.env.local vendor .claude no-such-file; }\n")
        r = self.wt("new", "feat/x")
        self.assertEqual(r.returncode, 0, r.stderr)
        for name in (".env", "apps/web/.env.local", "vendor/lib/a", ".claude/local", ".claude/tracked"):
            self.assertTrue((self.folder("feat-x") / name).is_file(), name)
        self.assertFalse((self.folder("feat-x") / ".claude" / ".claude").exists())
        self.assertFalse((self.folder("feat-x") / "no-such-file").exists())

    def test_copy_from_main_stops_in_the_main_checkout(self) -> None:
        r = self.wt("copy-from-main", ".env")
        self.assertEqual(r.returncode, 1)
        self.assertIn("inside a worktree other than the main checkout", r.stderr)

    def fake(self, name: str, script: str) -> None:
        (self.root / "bin" / name).write_text(f"#!/bin/sh\n{script}\n", encoding="utf-8")
        (self.root / "bin" / name).chmod(0o755)

    def test_name_comes_from_the_current_worktree(self) -> None:
        self.wt("new", "feat/Foo_bar")
        subfolder = self.folder("feat-Foo_bar") / "sub"
        subfolder.mkdir()
        self.assertEqual(self.wt("name", cwd=subfolder).stdout, "feat-foo-bar\n")

    def test_start_runs_a_terminal_named_after_the_worktree_and_role_and_prints_the_name(self) -> None:
        calls = self.root / "hc-calls"
        self.fake("hc", f"""echo "$*" >> '{calls}'; echo '{{"address": "t9"}}'""")
        self.wt("new", "feat/x")
        r = self.wt_bg("start", "web", "yarn", "start", cwd=self.folder("feat-x"))
        self.assertEqual(r.stdout, "feat-x-web\n", r.stderr)
        self.assertEqual(
            calls.read_text(encoding="utf-8"),
            f"run --bg --json --no-parent --name feat-x-web --cwd {self.folder('feat-x')}"
            " --label wt=wt-repo-feat-x -- yarn start\n",
        )

    def test_start_shortens_a_long_worktree_name_to_fit_a_terminal_name(self) -> None:
        self.fake("hc", ":")
        self.wt("new", "feat/code-scan-diagnostics-again")
        r = self.wt_bg("start", "sidekiq", "x", cwd=self.folder("feat-code-scan-diagnostics-again"))
        self.assertEqual(r.stdout, "feat-code-scan-diagnosti-sidekiq\n", r.stderr)
        self.assertEqual(len(r.stdout.strip()), 32)

    def test_start_fails_when_the_terminal_cannot_be_opened(self) -> None:
        self.fake("hc", "exit 1")
        self.wt("new", "feat/x")
        self.assertEqual(self.wt_bg("start", "web", "yarn", cwd=self.folder("feat-x")).returncode, 1)

    def test_start_and_stop_refuse_the_main_checkout_without_calling_hc(self) -> None:
        calls = self.root / "hc-calls"
        self.fake("hc", f"""echo "$*" >> '{calls}'""")
        for args in (("start", "web", "yarn"), ("stop",)):
            r = self.wt_bg(*args)
            self.assertEqual(r.returncode, 1, args)
            self.assertIn("inside a worktree other than the main checkout", r.stderr)
        self.assertFalse(calls.exists())

    def test_stop_kills_the_terminals_with_the_label_of_this_worktree(self) -> None:
        calls = self.root / "hc-calls"
        listed = '{"terminals": [{"address": "t1"}, {"address": "t2"}]}'
        self.fake("hc", f"""echo "$*" >> '{calls}'; if [ "$1" = ls ]; then echo '{listed}'; fi""")
        self.wt("new", "feat/x")
        r = self.wt_bg("stop", cwd=self.folder("feat-x"))
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(
            calls.read_text(encoding="utf-8").splitlines(),
            ["ls --json --label wt=wt-repo-feat-x", "kill t1", "kill t2"],
        )

    def test_wait_continues_when_the_url_answers(self) -> None:
        calls = self.root / "curl-calls"
        self.fake("curl", f"""echo "$*" >> '{calls}'""")
        self.assertEqual(self.wt_bg("wait", "http://localhost:22000", "t9").returncode, 0)
        self.assertEqual(
            calls.read_text(encoding="utf-8").splitlines(),
            ["-sf -o /dev/null --max-time 30 http://localhost:22000"],
        )

    def test_wait_fails_with_the_terminal_output_when_the_url_never_answers(self) -> None:
        self.fake("curl", "exit 7")
        self.fake("sleep", ":")
        self.fake("hc", "echo Failed to start proxy.")
        r = self.wt_bg("wait", "http://localhost:22000", "t9")
        self.assertEqual(r.returncode, 1)
        self.assertIn("no answer at http://localhost:22000", r.stderr)
        self.assertIn("Failed to start proxy.", r.stderr)

    def test_stops_outside_a_git_repository(self) -> None:
        outside = self.root / "plain"
        outside.mkdir()
        r = self.wt("ls", cwd=outside)
        self.assertEqual(r.returncode, 1)
        self.assertIn("run this inside a git repository", r.stderr)

    def test_stops_with_usage_when_arguments_are_wrong(self) -> None:
        for args in (("new",), ("new", "-b"), ("new", "a", "b"), ("rm",), ("path",), ("copy-from-main",), ("nonsense",)):
            r = self.wt(*args)
            self.assertEqual(r.returncode, 1, args)
            self.assertNotEqual(r.stderr.strip(), "", args)
        for args in (("start",), ("start", "web"), ("wait", "url"), ("nonsense",)):
            r = self.wt_bg(*args)
            self.assertEqual(r.returncode, 1, args)
            self.assertNotEqual(r.stderr.strip(), "", args)

    def test_stops_when_the_branch_already_has_a_worktree(self) -> None:
        self.wt("new", "feat/x")
        r = self.wt("new", "feat/x")
        self.assertEqual(r.returncode, 1)
        self.assertIn("already has a worktree", r.stderr)

    def test_stops_when_two_branches_would_share_a_folder_name(self) -> None:
        self.wt("new", "feat/x")
        r = self.wt("new", "feat-x")
        self.assertEqual(r.returncode, 1)
        self.assertIn("already exists", r.stderr)
        self.assertEqual(self.git("branch", "--list", "feat-x"), "")

    def test_rm_stops_on_uncommitted_changes_unless_forced(self) -> None:
        self.wt("new", "feat/x")
        (self.folder("feat-x") / "dirty.txt").write_text("x", encoding="utf-8")
        r = self.wt("rm", "feat/x")
        self.assertEqual(r.returncode, 1)
        self.assertIn("uncommitted changes", r.stderr)
        self.assertTrue(self.folder("feat-x").is_dir())
        self.assertEqual(self.wt("rm", "-f", "feat/x").returncode, 0)
        self.assertFalse(self.folder("feat-x").exists())

    def test_rm_and_path_stop_for_an_unknown_branch(self) -> None:
        for args in (("rm", "nope"), ("path", "nope")):
            r = self.wt(*args)
            self.assertEqual(r.returncode, 1, args)
            self.assertIn("no worktree for branch", r.stderr)

    def test_new_and_rm_report_their_stages_on_stderr_and_keep_stdout_for_json(self) -> None:
        self.recipe("wt_setup() { echo installing; }\nwt_teardown() { :; }\n")
        new = self.wt("new", "feat/x")
        json.loads(new.stdout)
        self.assertIn("wt: creating worktree: ", new.stderr)
        self.assertIn("wt: running wt_setup (log: ", new.stderr)
        self.assertNotIn("installing", new.stderr)
        rm = self.wt("rm", "feat/x")
        self.assertIn("wt: running wt_teardown (log: ", rm.stderr)
        self.assertIn("wt: removing worktree: ", rm.stderr)

    def test_on_a_terminal_the_last_log_line_is_shown_while_setup_runs(self) -> None:
        self.recipe("wt_setup() { echo downloading-gems; sleep 2; }\n")
        terminal, stderr = pty.openpty()
        self.addCleanup(os.close, terminal)
        r = subprocess.run(
            ["sh", str(WT), "new", "feat/x"],
            cwd=self.main,
            env=self.env,
            stdout=subprocess.PIPE,
            stderr=stderr,
            text=True,
            timeout=30,
            check=False,
        )
        self.addCleanup(os.close, stderr)
        os.set_blocking(terminal, False)
        shown = os.read(terminal, 65536)
        self.assertEqual(r.returncode, 0, shown.decode())
        self.assertEqual(json.loads(r.stdout)["branch"], "feat/x")
        self.assertRegex(shown.decode(), r"\d+s downloading-gems")

    def zsh(self, script: str, *args: str, cwd: Path, in_herdr: bool = False) -> subprocess.CompletedProcess[str]:
        env = {k: v for k, v in self.env.items() if k != "HC_TERMINAL_ID"}
        if in_herdr:
            env["HC_TERMINAL_ID"] = "t1"
        return subprocess.run(
            ["zsh", "-f", "-c", f'compdef() {{}}; source "$0"; {script}', str(WT_ZSH), *args],
            cwd=cwd,
            env=env,
            capture_output=True,
            text=True,
            check=True,
        )

    def zsh_wt_rm(self, start: Path, *args: str) -> tuple[int, str]:
        r = self.zsh('wt rm "$@" > /dev/null 2>&1; echo $?; pwd', *args, cwd=start)
        exit_status, end = r.stdout.splitlines()
        return int(exit_status), end

    def fake_herdr(self) -> Path:
        calls = self.root / "herdr-calls"
        spaces = {
            "spaces": [
                {"id": "sp-task", "folder": str(self.folder("feat-x")), "machine": None},
                {"id": "sp-main", "folder": str(self.main), "machine": None},
                {"id": "sp-remote", "folder": str(self.folder("feat-x")), "machine": "vps"},
            ]
        }
        fake = self.root / "bin" / "herdr-app"
        fake.write_text(
            f"#!/bin/sh\nif [ \"$1\" = ls ]; then echo '{json.dumps(spaces)}'; else echo \"$*\" >> '{calls}'; fi\n",
            encoding="utf-8",
        )
        fake.chmod(0o755)
        return calls

    def test_shell_new_in_herdr_opens_a_space_without_moving_focus_and_still_prints_json(self) -> None:
        calls = self.fake_herdr()
        r = self.zsh("wt new feat/x", cwd=self.main, in_herdr=True)
        self.assertEqual(json.loads(r.stdout)["branch"], "feat/x")
        self.assertEqual(
            calls.read_text(encoding="utf-8").strip(),
            f"do space.new --name feat/x --folder {self.folder('feat-x')} --focus false",
        )

    def test_shell_rm_in_herdr_closes_only_the_space_of_that_worktree(self) -> None:
        calls = self.fake_herdr()
        self.wt("new", "feat/x")
        self.zsh("wt rm feat/x", cwd=self.main, in_herdr=True)
        self.assertEqual(calls.read_text(encoding="utf-8").strip(), "do space.close --id sp-task --confirmed true")

    def test_shell_rm_that_fails_keeps_the_space(self) -> None:
        calls = self.fake_herdr()
        self.wt("new", "feat/x")
        (self.folder("feat-x") / "dirty.txt").write_text("x", encoding="utf-8")
        self.zsh("wt rm feat/x || true", cwd=self.main, in_herdr=True)
        self.assertFalse(calls.exists())

    def test_shell_outside_herdr_leaves_spaces_alone(self) -> None:
        calls = self.fake_herdr()
        self.zsh("wt new feat/x && wt rm feat/x", cwd=self.main)
        self.assertFalse(calls.exists())

    def test_shell_rm_from_inside_the_worktree_ends_in_the_main_checkout(self) -> None:
        self.wt("new", "feat/x")
        subfolder = self.folder("feat-x") / "sub"
        subfolder.mkdir()
        self.assertEqual(self.zsh_wt_rm(subfolder, "-f", "feat/x"), (0, str(self.main)))
        self.assertFalse(self.folder("feat-x").exists())

    def test_shell_rm_that_fails_stays_where_it_was(self) -> None:
        self.wt("new", "feat/x")
        (self.folder("feat-x") / "dirty.txt").write_text("x", encoding="utf-8")
        self.assertEqual(self.zsh_wt_rm(self.folder("feat-x"), "feat/x"), (1, str(self.folder("feat-x"))))

    def test_shell_rm_from_outside_does_not_move(self) -> None:
        self.wt("new", "feat/x")
        self.wt("new", "feat/x-2")
        self.assertEqual(self.zsh_wt_rm(self.folder("feat-x-2"), "feat/x"), (0, str(self.folder("feat-x-2"))))
        self.assertFalse(self.folder("feat-x").exists())

    def test_failing_setup_stops_and_keeps_the_worktree(self) -> None:
        self.recipe("wt_setup() { echo boom >&2; return 1; }\n")
        r = self.wt("new", "feat/x")
        self.assertEqual(r.returncode, 1)
        self.assertIn("setup failed", r.stderr)
        self.assertTrue(self.folder("feat-x").is_dir())

    def test_failing_teardown_stops_unless_forced(self) -> None:
        self.recipe("wt_teardown() { return 1; }\n")
        self.wt("new", "feat/x")
        r = self.wt("rm", "feat/x")
        self.assertEqual(r.returncode, 1)
        self.assertIn("teardown failed", r.stderr)
        self.assertTrue(self.folder("feat-x").is_dir())
        self.assertEqual(self.wt("rm", "-f", "feat/x").returncode, 0)


class ToypoApiPortsTest(unittest.TestCase):
    def chosen_ports(self, worktrees: list[dict[str, str]], listening: int = 0) -> str:
        with tempfile.TemporaryDirectory() as tmp:
            fake_commands = Path(tmp) / "bin"
            worktree = Path(tmp) / "feat-a"
            fake_commands.mkdir()
            worktree.mkdir()
            for name, script in (("wt", f"echo '{json.dumps(worktrees)}'"), ("nc", f'[ "$3" = {listening} ]')):
                (fake_commands / name).write_text(f"#!/bin/sh\n{script}\n", encoding="utf-8")
                (fake_commands / name).chmod(0o755)
            r = subprocess.run(
                ["sh", "-ec", '. "$0"; choose_free_ports; echo $postgis_port $redis_port $rails_port', str(TOYPO_API_RECIPE)],
                cwd=worktree,
                env={**os.environ, "PATH": f"{fake_commands}{os.pathsep}{os.environ['PATH']}"},
                capture_output=True,
                text=True,
                check=True,
            )
            return r.stdout.strip()

    def test_the_first_worktree_gets_the_first_ports(self) -> None:
        self.assertEqual(self.chosen_ports([{"branch": "x"}]), "20000 21000 22000")

    def test_skips_ports_assigned_to_other_worktrees_even_when_nothing_listens(self) -> None:
        others = [{"local": "http://localhost:22000"}, {"local": "http://localhost:22001"}, {"branch": "no-database"}]
        self.assertEqual(self.chosen_ports(others), "20002 21002 22002")

    def test_skips_ports_where_any_of_the_three_is_already_listening(self) -> None:
        for port in (20000, 21000, 22000):
            self.assertEqual(self.chosen_ports([], listening=port), "20001 21001 22001", port)


if __name__ == "__main__":
    unittest.main()
