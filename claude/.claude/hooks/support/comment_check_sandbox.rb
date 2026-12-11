require "fileutils"
require "tmpdir"
require_relative "hook_runner"

class CommentCheckSandbox
  HOOK = File.expand_path("../comment_check/comment_check.rb", __dir__)

  def initialize
    @dir = Dir.mktmpdir("comment_check")
  end

  def remove
    FileUtils.remove_entry(@dir)
  end

  def edit(path, old, new, session_id: "s1")
    run(session_id, "Edit", { "file_path" => path, "old_string" => old, "new_string" => new }, {})
  end

  def write(path, content, original: nil)
    run("s1", "Write", { "file_path" => path, "content" => content }, { "originalFile" => original })
  end

  def script(name, content)
    path = File.join(@dir, name)
    File.write(path, content)
    path
  end

  def help_text
    Open3.capture2(HookRunner::RUBY, HOOK, "--help").first
  end

  private

  def run(session_id, tool_name, tool_input, tool_response)
    input = { "session_id" => session_id, "tool_name" => tool_name, "tool_input" => tool_input, "tool_response" => tool_response }
    result = HookRunner.run(HOOK, input, env: { "TMPDIR" => @dir })
    raise "comment_check failed (#{result.status}): #{result.stderr}" unless result.status.zero? && result.stderr.empty?
    result.json
  end
end

module CommentCheckAssertions
  def assert_sent_back(out, message = nil)
    refute_nil out, message
    assert_equal "block", out["decision"], message
  end

  def assert_passed(out, message = nil)
    assert_nil out, message
  end
end
