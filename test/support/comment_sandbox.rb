require "json"
require_relative "sandbox"

class CommentSandbox < Sandbox
  HOOK = File.join(DOTFILES, "harness/guardrails/comment/hook")

  def edit(file, old, new, session_id: "s1")
    hook(session_id, "Edit", { "file_path" => file, "old_string" => old, "new_string" => new }, {})
  end

  def write_tool(file, content, original: nil)
    hook("s1", "Write", { "file_path" => file, "content" => content }, { "originalFile" => original })
  end

  def script(name, content) = write(name, content)
  def help_text = run_ruby(HOOK, "--help").stdout

  private

  def hook(session_id, tool_name, tool_input, tool_response)
    input = { "session_id" => session_id, "tool_name" => tool_name, "tool_input" => tool_input, "tool_response" => tool_response }
    result = run_ruby(HOOK, input: input.to_json, env: { "TMPDIR" => root })
    raise "comment hook failed (#{result.exit_code}): #{result.stderr}" unless result.success? && result.stderr.empty?
    result.json
  end
end
