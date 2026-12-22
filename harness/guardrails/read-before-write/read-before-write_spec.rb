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

  def verdict(result)
    return :pass if result.success? && result.output.empty?
    return :deny if result.success? && result.json.dig("hookSpecificOutput", "permissionDecision") == "deny"
    raise "broken: exit #{result.exit_code}: #{result.output}"
  end

  def reason(result) = result.json.dig("hookSpecificOutput", "permissionDecisionReason")

  requirement "表の拡張子のコードを design-principles 未読で書くと、read-before-write は、止めて読み直しを伝える" do
    it "止める" do
      %w[Edit Write].each do |tool|
        result = hook(CODE, tool:)
        expect(verdict(result)).to eq :deny
        expect(reason(result)).to include("design-principles", "retry the same write")
      end
      ["app.lua", "plugin.vim", "task.rake"].each do |name|
        expect(verdict(hook("/Users/tester/project/#{name}"))).to eq :deny
      end
      expect(verdict(hook("/Users/tester/project/hook"))).to eq :pass
      blocked = hook(CODE)
      expect(verdict(hook(CODE, records: [record(reason(blocked))]))).to eq :deny
      skill_md = { file_path: "/Users/tester/.claude/skills/design-principles/SKILL.md" }
      expect(verdict(hook(CODE, records: tool("Read", skill_md, is_error: true)))).to eq :pass
      expect(verdict(hook(CODE, records: tool("Skill", { skill: "design-principles" }, is_error: true)))).to eq :pass
    end
  end

  requirement "md を書く前に writing-rules と nihongo のどちらかが未読なら、read-before-write は、足りない名前を全部出して止める" do
    it "止める" do
      both = hook(MD)
      expect(verdict(both)).to eq :deny
      expect(reason(both)).to include("writing-rules", "nihongo")
      half = hook(MD, records: tool("Skill", { skill: "writing-rules" }))
      expect(verdict(half)).to eq :deny
      expect(reason(half)).to include("nihongo")
      expect(reason(half)).not_to include("writing-rules")
    end
  end

  requirement "docs/plans の下の yml を書く前に ears.md が未読なら、read-before-write は、ears.md の場所を出して止める" do
    it "止める" do
      result = hook(PLAN)
      expect(verdict(result)).to eq :deny
      expect(reason(result)).to include("ears.md", "~/.claude/skills/write-plan/ears.md")
    end
  end

  requirement "要るスキルを読んだ会話では、read-before-write は、同じ種類の書き込みを止めない" do
    it "止めない" do
      skill = tool("Skill", { skill: "design-principles" })
      skill_md = tool("Read", { file_path: "/Users/tester/.claude/skills/design-principles/SKILL.md" })
      slash = [record("<command-message>design-principles</command-message>\n<command-name>/design-principles</command-name>")]
      expect([skill, skill_md, slash].map { |records| verdict(hook(CODE, records:)) }).to all(eq :pass)
      md = tool("Skill", { skill: "writing-rules" }) + tool("Skill", { skill: "nihongo" })
      expect(verdict(hook(MD, records: md))).to eq :pass
      ears = tool("Read", { file_path: "/Users/tester/.claude/skills/write-plan/ears.md" })
      expect(verdict(hook(PLAN, records: ears))).to eq :pass
    end
  end

  requirement "一時フォルダ・Obsidian の vault・Claude のメモリ・サブエージェントへの書き込みを、read-before-write は、止めない" do
    it "止めない" do
      expect(verdict(hook(world.path("app.rb")))).to eq :pass
      expect(verdict(hook("/private/tmp/rbw-target.rb"))).to eq :pass
      vault = "/Users/tester/Library/Mobile Documents/iCloud~md~obsidian/Documents/my-vault/note.md"
      expect(verdict(hook(vault, env: { "HOME" => "/Users/tester" }))).to eq :pass
      expect(verdict(hook("/Users/tester/.claude/projects/-repo/memory/memo.md"))).to eq :pass
      expect(verdict(hook(CODE, extra: { agent_id: "a1", agent_type: "general-purpose" }))).to eq :pass
    end
  end

  requirement "hook の部品が読み込めない時と、会話の記録が読めない時は、read-before-write は、書き込みを止めない" do
    it "止めない" do
      expect(verdict(hook(CODE, transcript_path: world.path("missing.jsonl")))).to eq :pass
      expect(verdict(hook(CODE, transcript_path: world.root))).to eq :pass
      ["class Broken\n", nil].each do |text|
        copy = Dir.mktmpdir("broken-", world.root)
        FileUtils.cp_r(File.join(Sandbox::DOTFILES, "harness/guardrails"), copy)
        file = File.join(copy, "guardrails/read-before-write/cli.rb")
        text ? File.write(file, text) : File.delete(file)
        input = { tool_name: "Write", tool_input: { file_path: CODE }, transcript_path: world.path("transcript.jsonl"), cwd: world.path("repo") }
        result = world.run_ruby(File.join(copy, "guardrails/hook"), "read-before-write", input: input.to_json)
        expect(result.exit_code).to eq 1
        expect(result.stdout).to eq ""
      end
    end
  end
end
