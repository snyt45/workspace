require_relative "sandbox"

class ConfidentialSandbox < Sandbox
  FOLDER = File.join(DOTFILES, "harness/guardrails/confidential")
  SCAN = File.join(FOLDER, "scan")
  HOOK = File.join(FOLDER, "hook")
  INTERNAL_WORD = "社内コード名ゼウス"

  attr_reader :repo

  def initialize
    super
    @repo = git_repository("repo")
  end

  def stage(file, text)
    write("repo/#{file}", text)
    git(repo, "add", file)
  end

  def commit(file, text)
    stage(file, text)
    git(repo, "commit", "-q", "-m", "x")
  end

  def with_upstream
    git(folder("remote.git"), "init", "-q", "--bare", "-b", "main")
    commit("README.md", "clean\n")
    git(repo, "remote", "add", "origin", path("remote.git"))
    git(repo, "push", "-q", "-u", "origin", "main")
  end

  def internal_words(text) = write("words", text)
  def visibility(value) = fake_command("gh", replies: { "repo view" => %({"visibility":"#{value}"}) })
  def gh_unknown = fake_command("gh", exit_code: 1)

  def scan_env(without_gitleaks: false)
    env = { "TMPDIR" => root, "CONFIDENTIAL_WORDS" => path("words") }
    env.merge!("HOME" => root, "PATH" => "#{path('bin')}:/usr/bin:/bin") if without_gitleaks
    env
  end

  def scan(*args, cwd: repo, without_gitleaks: false) = run([SCAN, *args], chdir: cwd, env: scan_env(without_gitleaks:))
  def findings(result) = result.stdout.lines.map { JSON.parse(it) }

  def check(command, session_id: "s1", cwd: repo, without_gitleaks: false)
    input = { "session_id" => session_id, "cwd" => cwd, "tool_input" => { "command" => command } }
    result = run_ruby(HOOK, input: input.to_json, env: scan_env(without_gitleaks:))
    raise "hook failed (#{result.exit_code}): #{result.stderr}" unless result.success? && result.stderr.empty?
    result.json
  end

  def help_text = run_ruby(HOOK, "--help").stdout
end
