require "json"
require_relative "../../../../scripts/test/support/sandbox"

class CommentCheckSandbox < Sandbox
  HOOK = File.expand_path("../comment_check/comment_check.rb", __dir__)

  def edit(file, old, new, session_id: "s1")
    hook(session_id, "Edit", { "file_path" => file, "old_string" => old, "new_string" => new }, {})
  end

  def write_tool(file, content, original: nil)
    hook("s1", "Write", { "file_path" => file, "content" => content }, { "originalFile" => original })
  end

  def script(name, content)
    write(name, content)
  end

  def help_text
    run_ruby(HOOK, "--help").stdout
  end

  private

  def hook(session_id, tool_name, tool_input, tool_response)
    input = { "session_id" => session_id, "tool_name" => tool_name, "tool_input" => tool_input, "tool_response" => tool_response }
    result = run_ruby(HOOK, input: input.to_json, env: { "TMPDIR" => root })
    raise "comment_check failed (#{result.exit_code}): #{result.stderr}" unless result.success? && result.stderr.empty?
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
