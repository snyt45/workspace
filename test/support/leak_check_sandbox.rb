require "fileutils"
require_relative "leak_scan_sandbox"

class LeakCheckSandbox < LeakScanSandbox
  HOOKS = File.join(DOTFILES, "claude/.claude/hooks")

  def initialize
    super
    FileUtils.mkdir_p(path("hooks/leak_check"))
    FileUtils.cp(File.join(HOOKS, "leak_check/leak_check.rb"), hook)
    FileUtils.cp_r(File.join(HOOKS, "lib"), path("hooks/lib"))
  end

  def with_upstream
    git(folder("remote.git"), "init", "-q", "--bare", "-b", "main")
    commit("README.md", "clean\n")
    git(repo, "remote", "add", "origin", path("remote.git"))
    git(repo, "push", "-q", "-u", "origin", "main")
  end

  def hook = path("hooks/leak_check/leak_check.rb")
  def without_leak_scan = FileUtils.rm(path("bin/leak-scan"))

  def check(command, session_id: "s1", cwd: repo, without_gitleaks: false)
    input = { "session_id" => session_id, "cwd" => cwd, "tool_input" => { "command" => command } }
    result = run_ruby(hook, input: input.to_json, env: scan_env(without_gitleaks:))
    raise "leak_check failed (#{result.exit_code}): #{result.stderr}" unless result.success? && result.stderr.empty?
    result.json
  end

  def help_text = run_ruby(hook, "--help").stdout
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
