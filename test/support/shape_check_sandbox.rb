require "json"
require_relative "sandbox"

class ShapeCheckSandbox < Sandbox
  FOLDER = File.join(DOTFILES, "claude/.claude/hooks/shape_check")
  HOOK = File.join(FOLDER, "shape_check.rb")
  SHAPES = File.join(FOLDER, "shapes.rb")

  def self.ruby_method(name, lines:) = "def #{name}\n#{"  x\n" * (lines - 2)}end\n"

  def edit(name, on_disk:, old:, new:, session_id: "s1")
    file = write(name, on_disk)
    hook({ "tool_name" => "Edit", "tool_input" => { "file_path" => file, "old_string" => old, "new_string" => new }, "session_id" => session_id })
  end

  def write_tool(name, content, original: nil, session_id: "s1")
    hook({ "tool_name" => "Write", "tool_input" => { "file_path" => path(name), "content" => content },
           "tool_response" => { "originalFile" => original }, "session_id" => session_id })
  end

  def shapes(name, content)
    result = run_ruby(SHAPES, write(name, content))
    raise "shapes.rb failed (#{result.exit_code}): #{result.stderr}" unless result.success?
    result.stdout.lines(chomp: true).map { it.split("\t").drop(1) }
  end

  def help_text = run_ruby(HOOK, "--help").stdout

  private

  def hook(input)
    result = run_ruby(HOOK, input: input.to_json, env: { "TMPDIR" => root })
    raise "shape_check failed (#{result.exit_code}): #{result.stderr}" unless result.success? && result.stderr.empty?
    result.json
  end
end
