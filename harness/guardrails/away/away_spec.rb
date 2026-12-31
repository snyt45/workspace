require "time"
require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"
require_relative "cli"

RSpec.part do
  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

  def run_away(idle: 0, human_before: nil, transcript: true, ioreg: :ok)
    if ioreg == :fail
      sandbox.fake_command("ioreg", exit_code: 1)
    else
      sandbox.fake_command("ioreg", replies: { "-c IOHIDSystem" => %("HIDIdleTime" = #{idle * 1_000_000_000}\n) })
    end
    path = sandbox.path(transcript ? "transcript.jsonl" : "missing.jsonl")
    if transcript
      record = { type: "user", origin: { kind: "human" }, message: { content: "hello" }, timestamp: (Time.now - human_before * 60).utc.iso8601(3) }
      sandbox.write("transcript.jsonl", "#{JSON.generate(record)}\n") if human_before
    end
    input = { tool_input: { command: "git push origin main" }, transcript_path: path }
    sandbox.run_ruby(File.join(Sandbox::DOTFILES, "harness/guardrails/hook"), "away", input: input.to_json)
  end

  requirement "ユーザーがいない間に PermissionRequest の入力を渡すと、hook away は、後に回してほかの作業を進め、戻った時に聞く事を書いた文で断る" do
    it "断る" do
      result = run_away(idle: 700, human_before: 20)
      expect(result.exit_code).to eq 0
      output = result.json.fetch("hookSpecificOutput")
      expect(output["hookEventName"]).to eq "PermissionRequest"
      expect(output.dig("decision", "behavior")).to eq "deny"
      expect(output.dig("decision", "message")).to include("The user is away", "Put it off", "continue other work", "when they are back")
    end
  end

  requirement "ユーザーがいる間に PermissionRequest の入力を渡すと、hook away は、何も出さずに終了コード0で終わる" do
    it "何も出さない" do
      recent_speech = run_away(idle: 700, human_before: 1)
      recent_mac = run_away(idle: 60, human_before: 20)
      expect([recent_speech.exit_code, recent_speech.output]).to eq [0, ""]
      expect([recent_mac.exit_code, recent_mac.output]).to eq [0, ""]
    end
  end

  requirement "Mac の操作の時間か会話の記録を読めない場合、hook away は、いると判定し、何も出さずに終わる" do
    it "何も出さない" do
      no_mac = run_away(idle: 700, human_before: 20, ioreg: :fail)
      no_transcript = run_away(idle: 700, transcript: false)
      expect([no_mac.exit_code, no_mac.output]).to eq [0, ""]
      expect([no_transcript.exit_code, no_transcript.output]).to eq [0, ""]
    end
  end
end
