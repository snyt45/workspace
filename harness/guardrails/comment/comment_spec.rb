require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"
require_relative "cli"

RSpec.part do
  let(:world) { Sandbox.new }
  after { world.cleanup }

  def hook(tool_name, file, tool_input, original: nil)
    input = { tool_name:, tool_input: tool_input.merge("file_path" => world.path(file)) }
    input[:tool_response] = original ? { "originalFile" => original } : {}
    world.run_ruby(File.join(Sandbox::DOTFILES, "harness/guardrails/hook"), "comment", input: input.to_json)
  end

  def edit(file, before, after)
    hook("Edit", file, { "old_string" => before, "new_string" => after })
  end

  def write_file(file, content, original: nil)
    hook("Write", file, { "content" => content }, original:)
  end

  def verdict(result)
    return :pass if result.success? && result.output.empty?
    return :notice if result.success? && result.stderr.empty? && !result.json.key?("decision") && context(result)
    raise "broken: exit #{result.exit_code}: #{result.output}"
  end

  def context(result) = result.json.dig("hookSpecificOutput", "additionalContext")

  requirement "コメントを足すと、comment は、止めずに、足した行と基本は消すことを知らせる" do
    it "知らせる" do
      result = edit("a.py", "x = 1", "# 回避策\nx = 1")
      expect(verdict(result)).to eq :notice
      expect(context(result)).to include("- # 回避策", Comment::Cli::ADVICE)
    end
  end
end
