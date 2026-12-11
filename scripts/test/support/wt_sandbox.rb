require "fileutils"
require "json"
require "open3"
require "pty"
require "socket"
require "tmpdir"

DOTFILES = File.expand_path("../../..", __dir__)

class WtSandbox
  WT = File.join(DOTFILES, "bin/bin/wt")
  WT_ZSH = File.join(DOTFILES, "zsh/.zshrc.d/wt.zsh")
  GIT_ENV = {
    "GIT_AUTHOR_NAME" => "t", "GIT_AUTHOR_EMAIL" => "t@example.com",
    "GIT_COMMITTER_NAME" => "t", "GIT_COMMITTER_EMAIL" => "t@example.com",
  }.freeze

  Result = Struct.new(:stdout, :stderr, :status) do
    def json
      JSON.parse(stdout)
    end
  end

  attr_reader :root, :main

  def initialize
    @root = File.realpath(Dir.mktmpdir)
    @main = File.join(root, "repo")
    @commands = File.join(root, "bin")
    FileUtils.mkdir_p([main, @commands])
    File.symlink(WT, File.join(@commands, "wt"))
    git("init", "-q", "-b", "main")
    git("commit", "-q", "--allow-empty", "-m", "first")
  end

  def clean_up
    FileUtils.rm_rf(root)
  end

  def env
    GIT_ENV.merge("PATH" => "#{@commands}:#{ENV['PATH']}", "HC_TERMINAL_ID" => nil)
  end

  def git(*args, cwd: main)
    output, status = Open3.capture2(env, "git", *args, chdir: cwd)
    raise "git #{args.join(' ')} failed" unless status.success?
    output
  end

  def wt(*args, cwd: main)
    Result.new(*Open3.capture3(env, WT, *args, chdir: cwd))
  end

  def wt_on_a_terminal(*args)
    PTY.open do |screen, wt_stderr|
      stdout, status = Open3.capture2(env, WT, *args, chdir: main, err: wt_stderr)
      Result.new(stdout, screen.read_nonblock(65_536), status)
    end
  end

  def zsh(script, cwd: main, in_herdr: false)
    zsh_env = in_herdr ? env.merge("HC_TERMINAL_ID" => "t1") : env
    Result.new(*Open3.capture3(zsh_env, "zsh", "-f", "-c", "compdef() {}; source #{WT_ZSH}; #{script}", chdir: cwd))
  end

  def recipe(text)
    File.write(File.join(main, ".wt.sh"), text)
  end

  def folder(name)
    File.join(root, "worktrees", "repo", name)
  end

  def log_of(name)
    File.join(git("rev-parse", "--absolute-git-dir", cwd: folder(name)).chomp, "wt.log")
  end

  def touch(path)
    write(path, "")
  end

  def write(path, text)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, text)
  end

  def command(name, script)
    path = File.join(@commands, name)
    File.write(path, "#!/bin/sh\n#{script}\n")
    File.chmod(0o755, path)
  end

  def fake_herdr_with_spaces
    spaces = [
      { "id" => "sp-task", "folder" => folder("feat-x"), "machine" => nil },
      { "id" => "sp-main", "folder" => main, "machine" => nil },
      { "id" => "sp-remote", "folder" => folder("feat-x"), "machine" => "vps" },
    ]
    calls = File.join(root, "herdr-calls")
    command("herdr-app", %(if [ "$1" = ls ]; then echo '#{JSON.generate('spaces' => spaces)}'; else echo "$*" >> '#{calls}'; fi))
    calls
  end
end
