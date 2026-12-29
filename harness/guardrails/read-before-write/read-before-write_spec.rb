require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"
require_relative "cli"

RSpec.part do
  let(:world) { Sandbox.new }
  after { world.cleanup }

  CODE = "/Users/tester/project/app.rb"
  MD = "/Users/tester/project/README.md"
  PLAN = "/Users/tester/project/docs/plans/plan.yml"

  def record(content, role: "user")
    { type: role, message: { role:, content: } }
  end

  def tool_use(name, input, id: "t")
    record([{ type: "tool_use", id:, name:, input: }], role: "assistant")
  end

  def tool(name, input, id: "t", is_error: nil)
    result = { type: "tool_result", tool_use_id: id, content: "ok" }
    result[:is_error] = is_error unless is_error.nil?
    [tool_use(name, input, id:), record([result], role: "user")]
  end

  def transcript(*records)
    world.write("transcript.jsonl", records.map { JSON.generate(it) }.join("\n") + "\n")
    world.path("transcript.jsonl")
  end

  def hook(file, tool: "Write", records: [], transcript_path: nil, extra: {}, env: {})
    input = { tool_name: tool, tool_input: { file_path: file }, transcript_path: transcript_path || transcript(*records), cwd: world.path("repo") }.merge(extra)
    world.run_ruby(File.join(Sandbox::DOTFILES, "harness/guardrails/hook"), "read-before-write", input: input.to_json, env:)
  end

  def subagent_hook(file, records: nil, parent: [], dir: "subagents", env: {})
    transcript(*parent)
    world.write("transcript/#{dir}/agent-a1.jsonl", records.map { JSON.generate(it) }.join("\n") + "\n") if records
    hook(file, transcript_path: world.path("transcript.jsonl"), extra: { agent_id: "a1", agent_type: "general-purpose" }, env:)
  end

  def verdict(result)
    return :pass if result.success? && result.output.empty?
    return :deny if result.success? && result.json.dig("hookSpecificOutput", "permissionDecision") == "deny"
    raise "broken: exit #{result.exit_code}: #{result.output}"
  end

  def reason(result) = result.json.dig("hookSpecificOutput", "permissionDecisionReason")

  requirement "会話の記録が読めない時は、read-before-write は、書き込みを止めない" do
    it "止めない" do
      expect(verdict(hook(CODE, transcript_path: world.path("missing.jsonl")))).to eq :pass
      expect(verdict(hook(CODE, transcript_path: world.root))).to eq :pass
    end
  end
end
