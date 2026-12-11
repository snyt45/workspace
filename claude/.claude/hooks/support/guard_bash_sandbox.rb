require "fileutils"
require "tmpdir"
require_relative "hook_runner"

class GuardBashSandbox
  HOOK = File.expand_path("../guard_bash/guard_bash.rb", __dir__)
  WORD = "example-production-cluster".freeze
  STOPPED = 2
  PASSED = 0

  def initialize
    @folder = Dir.mktmpdir("guard_bash")
    @hook = File.join(@folder, "guard_bash.rb")
    FileUtils.cp(HOOK, @hook)
    words_file_says("# 見本\n\n#{WORD}\n")
  end

  def remove
    FileUtils.remove_entry(@folder)
  end

  def words_file_says(words)
    path = File.join(@folder, "production-words")
    words ? File.write(path, words) : FileUtils.rm_f(path)
  end

  def run(command)
    HookRunner.run(@hook, "tool_input" => { "command" => command })
  end
end

module GuardBashAssertions
  def assert_stops(command, says: "")
    result = @s.run(command)
    assert_equal GuardBashSandbox::STOPPED, result.status, "止まらなかった: #{command}"
    assert result.stderr.start_with?("【hook guard_bash】"), result.stderr
    assert_includes result.stderr, says
  end

  def assert_passes(command)
    result = @s.run(command)
    assert_equal GuardBashSandbox::PASSED, result.status, "止まった: #{command}\n#{result.stderr}"
    assert_equal "", result.stderr
  end
end
