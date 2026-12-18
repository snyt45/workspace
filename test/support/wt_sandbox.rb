require "pty"
require_relative "sandbox"

class WtSandbox < Sandbox
  WT = File.join(DOTFILES, "harness/tools/wt/wt")
  NOT_IN_HERDR = { "HC_TERMINAL_ID" => nil }

  attr_reader :main

  def initialize
    super
    File.symlink(WT, path("bin/wt"))
    @main = git_repository("repo")
    git(main, "commit", "-q", "--allow-empty", "-m", "first")
  end

  def recipe(text) = write("repo/.wt.sh", text)

  def wt_on_a_terminal(*args)
    PTY.open do |screen, wt_stderr|
      env = GIT_IDENTITY.merge(NOT_IN_HERDR).merge("PATH" => "#{path('bin')}:#{ENV['PATH']}")
      stdout, status = Open3.capture2(env, WT, *args, chdir: main, err: wt_stderr)
      Run.new(stdout, screen.read_nonblock(65_536), status.exitstatus)
    end
  end
end
