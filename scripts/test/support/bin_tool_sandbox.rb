require "json"
require_relative "sandbox"

class BinToolSandbox < Sandbox
  BIN = File.expand_path("../../../bin/bin", __dir__)

  HERDR_TERMINALS = [{ "terminal" => "T-other", "pane" => "P-other" }, { "terminal" => "T-own", "pane" => "P0" }].freeze
  HERDR_NEXT_PANE = <<~'RUBY'.freeze
    unless ARGV.first == "ls"
      count = File.readlines(File.join(folder, "herdr-app.calls")).size - 1
      puts({ "pane" => "P#{count}" }.to_json)
    end
  RUBY

  def initialize
    super
    folder("work")
    fake_command("open")
  end

  def fake_fzf
    fake_command("fzf", reads_input: true)
  end

  def fake_herdr_app
    listing = { "spaces" => [{ "tabs" => [{ "terminals" => HERDR_TERMINALS }] }] }.to_json
    fake_command("herdr-app", replies: { "ls" => "#{listing}\n" }, then_ruby: HERDR_NEXT_PANE)
  end

  def herdr_splits
    herdr_actions.map { |call| [option(call, "--pane"), option(call, "--direction")] }
  end

  def herdr_split_start_folders
    herdr_actions.map { |call| JSON.parse(option(call, "--argv")).last }
  end

  def fzf_input
    input("fzf")
  end

  def work_dir
    path("work")
  end

  def run_tool(tool, *args, fzf_picks: nil, in_a_herdr_pane: false)
    fake_command("fzf", reads_input: true, picks: fzf_picks) if fzf_picks
    env = { "HC_TERMINAL_ID" => in_a_herdr_pane ? "T-own" : nil }
    run([File.join(BIN, tool), *args], env: env, chdir: work_dir)
  end

  def work_git(*args)
    git(work_dir, *args)
  end

  def commit(subject)
    write("work/#{subject}.txt", subject)
    work_git("add", ".")
    work_git("commit", "-q", "-m", subject)
  end

  def branch_with_a_new_commit(branch)
    work_git("checkout", "-q", "-b", branch)
    write("work/#{branch}.txt", branch)
    work_git("add", ".")
    git(work_dir, "commit", "-q", "-m", branch, env: { "GIT_COMMITTER_DATE" => "2099-01-01T00:00:00" })
    work_git("checkout", "-q", "main")
  end

  def stage_a_change
    write("work/change.txt", "change")
    work_git("add", ".")
  end

  def clone_of_a_repository_with_branch(branch)
    origin = git_repository("origin")
    write("origin/a.txt", "a")
    git(origin, "add", ".")
    git(origin, "commit", "-q", "-m", "first")
    git(origin, "branch", branch)
    git(root, "clone", "-q", origin, work_dir)
  end

  private

  def herdr_actions
    calls("herdr-app").select { |call| call[0] == "do" }
  end

  def option(call, name)
    call[call.index(name) + 1]
  end
end
