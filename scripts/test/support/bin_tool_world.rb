require "json"
require_relative "sandbox"

class BinToolWorld
  BIN = File.expand_path("../../../bin/bin", __dir__)

  RECORDING = <<~'RUBY'.freeze
    #!/usr/bin/ruby
    require "json"
    folder = File.dirname(__FILE__)
    name = File.basename(__FILE__)
    File.open(File.join(folder, "#{name}.calls"), "a") { |calls| calls.puts(ARGV.to_json) }
  RUBY

  FZF = <<~'RUBY'.freeze
    input = STDIN.read
    File.write(File.join(folder, "fzf.input"), input)
    pick = ENV["FZF_PICKS"]
    exit 130 if pick.nil?
    puts input.lines.find { |line| line.include?(pick) }
  RUBY

  HERDR_APP = <<~'RUBY'.freeze
    if ARGV.first == "ls"
      terminals = [{ "terminal" => "T-other", "pane" => "P-other" }, { "terminal" => "T-own", "pane" => "P0" }]
      puts({ "spaces" => [{ "tabs" => [{ "terminals" => terminals }] }] }.to_json)
    else
      count = File.readlines(File.join(folder, "herdr-app.calls")).size - 1
      puts({ "pane" => "P#{count}" }.to_json)
    end
  RUBY

  def initialize
    @sandbox = Sandbox.new
    FileUtils.mkdir_p(@sandbox.path("work"))
    fake("open")
  end

  def cleanup
    @sandbox.cleanup
  end

  def fake(name, body = "")
    @sandbox.write("bin/#{name}", RECORDING + body, executable: true)
  end

  def fake_fzf
    fake("fzf", FZF)
  end

  def fake_herdr_app
    fake("herdr-app", HERDR_APP)
  end

  def calls(name)
    file = @sandbox.path("bin/#{name}.calls")
    File.exist?(file) ? File.readlines(file).map { |line| JSON.parse(line) } : []
  end

  def herdr_splits
    calls("herdr-app").select { |call| call[0] == "do" }.map { |call| [option(call, "--pane"), option(call, "--direction")] }
  end

  def herdr_split_start_folders
    calls("herdr-app").select { |call| call[0] == "do" }.map { |call| JSON.parse(option(call, "--argv")).last }
  end

  def fzf_input
    @sandbox.read("bin/fzf.input")
  end

  def work_dir
    @sandbox.path("work")
  end

  def run(tool, *args, fzf_picks: nil, in_a_herdr_pane: false)
    env = Sandbox::GIT_IDENTITY.merge(
      "PATH" => "#{@sandbox.path('bin')}:#{ENV['PATH']}",
      "FZF_PICKS" => fzf_picks,
      "HC_TERMINAL_ID" => in_a_herdr_pane ? "T-own" : nil,
    )
    @sandbox.run([File.join(BIN, tool), *args], env: env, chdir: work_dir)
  end

  def git(*args)
    @sandbox.git(work_dir, *args)
  end

  def commit(subject)
    @sandbox.write("work/#{subject}.txt", subject)
    git("add", ".")
    git("commit", "-q", "-m", subject)
  end

  def branch_with_a_new_commit(branch)
    git("checkout", "-q", "-b", branch)
    @sandbox.write("work/#{branch}.txt", branch)
    git("add", ".")
    @sandbox.git(work_dir, "commit", "-q", "-m", branch, env: { "GIT_COMMITTER_DATE" => "2099-01-01T00:00:00" })
    git("checkout", "-q", "main")
  end

  def stage_a_change
    @sandbox.write("work/change.txt", "change")
    git("add", ".")
  end

  def clone_of_a_repository_with_branch(branch)
    origin = @sandbox.path("origin")
    FileUtils.mkdir_p(origin)
    @sandbox.git(origin, "init", "-q", "-b", "main")
    @sandbox.write("origin/a.txt", "a")
    @sandbox.git(origin, "add", ".")
    @sandbox.git(origin, "commit", "-q", "-m", "first")
    @sandbox.git(origin, "branch", branch)
    @sandbox.git(@sandbox.root, "clone", "-q", origin, work_dir)
  end

  private

  def option(call, name)
    call[call.index(name) + 1]
  end
end
