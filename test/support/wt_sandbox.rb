require "json"
require "pty"
require "socket"
require_relative "sandbox"

class WtSandbox < Sandbox
  TOOLS = File.join(DOTFILES, "bin/bin")
  WT = File.join(TOOLS, "wt")
  WT_ZSH = File.join(DOTFILES, "zsh/.zshrc.d/wt.zsh")
  NOT_IN_HERDR = { "HC_TERMINAL_ID" => nil }

  attr_reader :main

  def initialize
    super
    File.symlink(WT, path("bin/wt"))
    @main = git_repository("repo")
    git(main, "commit", "-q", "--allow-empty", "-m", "first")
  end

  def repo_git(*args, cwd: main) = git(cwd, *args)
  def wt(*args, cwd: main) = run([WT, *args], env: NOT_IN_HERDR, chdir: cwd)

  def wt_in_herdr(*args, cwd: main) = run([WT, *args], env: { "HC_TERMINAL_ID" => "t1" }, chdir: cwd)

  def wt_with_path(path, *args, env: NOT_IN_HERDR) = run([WT, *args], env: env.merge("PATH" => path), chdir: main)

  def wt_on_a_terminal(*args)
    PTY.open do |screen, wt_stderr|
      env = GIT_IDENTITY.merge(NOT_IN_HERDR).merge("PATH" => "#{path('bin')}:#{ENV['PATH']}")
      stdout, status = Open3.capture2(env, WT, *args, chdir: main, err: wt_stderr)
      Run.new(stdout, screen.read_nonblock(65_536), status.exitstatus)
    end
  end

  def zsh(script, cwd: main, in_herdr: false)
    env = in_herdr ? { "HC_TERMINAL_ID" => "t1" } : NOT_IN_HERDR
    run(["zsh", "-f", "-c", "compdef() {}; source #{WT_ZSH}; #{script}"], env:, chdir: cwd)
  end

  # origin（main の既定ブランチ付き）を足す。main は origin と同じ所から始まる
  def add_origin
    git(path, "init", "-q", "--bare", "-b", "main", path("origin.git"))
    repo_git("remote", "add", "origin", path("origin.git"))
    repo_git("push", "-q", "origin", "main")
    repo_git("remote", "set-head", "origin", "main")
  end

  def commit_on_main(subject) = repo_git("commit", "-q", "--allow-empty", "-m", subject)
  def push_main = repo_git("push", "-q", "origin", "main")
  def drop_last_commit_of_main = repo_git("reset", "-q", "--hard", "HEAD~1")
  def subject_of(name) = git(worktree_folder(name), "log", "-1", "--format=%s")

  def recipe(text) = write("repo/.wt.sh", text)
  def worktree_folder(name) = path("worktrees", "repo", name)
  def log_of(name) = File.join(git(worktree_folder(name), "rev-parse", "--absolute-git-dir"), "wt.log")

  def touch(file)
    FileUtils.mkdir_p(File.dirname(file))
    File.write(file, "")
  end

  def herdr_has_spaces
    spaces = [
      { "id" => "sp-task", "folder" => worktree_folder("feat-x"), "machine" => nil },
      { "id" => "sp-main", "folder" => main, "machine" => nil },
      { "id" => "sp-remote", "folder" => worktree_folder("feat-x"), "machine" => "vps" },
    ]
    fake_command("herdr-app", replies: { "ls" => JSON.generate("spaces" => spaces) })
  end

  def herdr_actions = calls("herdr-app").reject { it == ["ls"] }.map { it.join(" ") }
end
