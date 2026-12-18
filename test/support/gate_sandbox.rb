require_relative "sandbox"

class GateSandbox < Sandbox
  GATE = File.join(DOTFILES, "harness/tools/gate/gate")
  HOOK = File.join(DOTFILES, "claude/.claude/hooks/gate_guard/gate_guard.rb")
  MESSAGE = "fix: 入力を検証する"

  attr_reader :repo

  def initialize
    super
    @repo = git_repository("repo")
    write("repo/app/a.txt", "a")
    write("repo/doc/readme.txt", "r")
    git(repo, "add", ".")
    git(repo, "commit", "-q", "-m", "first")
  end

  def gate(*args, env: {}) = run([GATE, *args], chdir: repo, env: { "CONFIDENTIAL_WORDS" => path("no-words") }.merge(env))
  def start(*globs, runs: [], message: MESSAGE) = gate("start", "step", *globs, *runs.flat_map { ["--run", it] }, "--msg", message)
  def edit(file, text = "changed") = write("repo/#{file}", text)
  def head = git(repo, "rev-parse", "HEAD")
  def subject = git(repo, "log", "-1", "--format=%s")
  def guard(command) = run_ruby(HOOK, input: { "tool_input" => { "command" => command }, "cwd" => repo }.to_json)
end
