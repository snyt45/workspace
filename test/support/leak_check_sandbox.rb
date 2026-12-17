require "fileutils"
require_relative "sandbox"

class LeakCheckSandbox < Sandbox
  HOOK = File.join(DOTFILES, "claude/.claude/hooks/leak_check/leak_check.rb")
  FAKE_TOKEN = "gh" + "p_" + "aB3dE5gH7jK9mN1pQ3sT5vW7yZ9bC1dE3fG5"
  INTERNAL_WORD = "社内コード名ゼウス"

  def initialize
    super
    @hooks_dir = folder("claude-hooks")
    @repo = git_repository("repo")
  end

  attr_reader :repo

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

  def internal_words(text) = write("claude-hooks/internal-words.txt", text)
  def visibility(value) = fake_command("gh", replies: { "repo view" => %({"visibility":"#{value}"}) })
  def gh_unknown = fake_command("gh", exit_code: 1)

  def check(command, session_id: "s1", cwd: repo, without_gitleaks: false)
    env = { "TMPDIR" => root, "CLAUDE_HOOKS_DIR" => @hooks_dir }
    env.merge!("HOME" => root, "PATH" => "#{path('bin')}:/usr/bin:/bin") if without_gitleaks
    input = { "session_id" => session_id, "cwd" => cwd, "tool_input" => { "command" => command } }
    result = run_ruby(HOOK, input: input.to_json, env:)
    raise "leak_check failed (#{result.exit_code}): #{result.stderr}" unless result.success? && result.stderr.empty?
    result.json
  end

  def help_text = run_ruby(HOOK, "--help").stdout
end

module LeakCheckAssertions
  def reason_of(out) = out.dig("hookSpecificOutput", "permissionDecisionReason")

  def assert_denied(out, says: "")
    refute_nil out, "止まらなかった"
    assert_equal "deny", out.dig("hookSpecificOutput", "permissionDecision")
    assert reason_of(out).start_with?("【hook leak_check】"), reason_of(out)
    assert_includes reason_of(out), says
  end

  def assert_passed(out, note: nil)
    if note
      assert_includes out.to_h["systemMessage"].to_s, note
    else
      assert_nil out, "止まった/出力があった: #{out}"
    end
    refute_equal "deny", out&.dig("hookSpecificOutput", "permissionDecision")
  end
end
