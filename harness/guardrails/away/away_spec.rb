require "time"
require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"
require_relative "cli"

RSpec.part do
  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

  def run_away(idle:, human_before:)
    sandbox.fake_command("ioreg", replies: { "-c IOHIDSystem" => %("HIDIdleTime" = #{idle * 1_000_000_000}\n) })
    path = sandbox.path("transcript.jsonl")
    record = { type: "user", origin: { kind: "human" }, message: { content: "hello" }, timestamp: (Time.now - human_before * 60).utc.iso8601(3) }
    sandbox.write("transcript.jsonl", "#{JSON.generate(record)}\n")
    input = { tool_input: { command: "git push origin main" }, transcript_path: path }
    sandbox.run_ruby(File.join(Sandbox::DOTFILES, "harness/guardrails/hook"), "away", input: input.to_json)
  end

  NOW = Time.utc(2026, 12, 31, 12, 0, 0)

  def with_env(values)
    saved = values.keys.to_h { [it, ENV[it]] }
    values.each { |name, value| value.nil? ? ENV.delete(name) : ENV[name] = value }
    yield
  ensure
    saved.each { |name, value| value.nil? ? ENV.delete(name) : ENV[name] = value }
  end

  def at(minutes_ago) = (NOW - minutes_ago * 60).iso8601(3)

  def human(text, minutes_ago) = { type: "user", origin: { kind: "human" }, message: { content: text }, timestamp: at(minutes_ago) }
  def tool_use(id, name) = { type: "assistant", message: { content: [{ type: "tool_use", id: id, name: name, input: {} }] }, timestamp: at(1) }
  def tool_result(id, text) = { type: "user", message: { content: [{ type: "tool_result", tool_use_id: id, content: text }] }, timestamp: at(1) }
  def queued_command(prompt, kind, minutes_ago)
    { type: "attachment", attachment: { type: "queued_command", prompt: prompt, origin: { kind: kind } }, timestamp: at(minutes_ago) }
  end

  def away?(idle:, records: [], worker: false, transcript: true)
    sandbox.fake_command("ioreg", replies: { "-c IOHIDSystem" => %("HIDIdleTime" = #{idle * 1_000_000_000}\n) })
    path = sandbox.path(transcript ? "transcript.jsonl" : "missing-transcript.jsonl")
    sandbox.write("transcript.jsonl", records.map { "#{JSON.generate(it)}\n" }.join) if transcript
    sandbox.fake_command("hc", replies: { "get T1 --json" => JSON.generate("labels" => { "lead" => "T0" }) }) if worker
    env = { "PATH" => "#{sandbox.path('bin')}:#{ENV['PATH']}", "HC_TERMINAL_ID" => worker ? "T1" : nil }
    with_env(env) { Presence.new({ transcript_path: path }, now: NOW).away? }
  end

  requirement "10分以内の記録がほかの端末の連絡と知らせと差し戻しだけなら、hook away は、ユーザーの発言に数えない" do
    it "数えない" do
      notification = { type: "user", origin: { kind: "task-notification" }, message: { content: "<task-notification>x</task-notification>" }, timestamp: at(1) }
      from_device = { type: "user", origin: { kind: "human" }, message: { content: '<hc from="t3sq">x</hc>' }, timestamp: at(1) }
      tag_device = { type: "user", origin: { kind: "human" }, message: { content: "<hc>x</hc>" }, timestamp: at(1) }
      records = [from_device, tag_device, queued_command('<hc from="t3sq">x</hc>', "human", 1),
                 queued_command("<task-notification>x</task-notification>", "task-notification", 1),
                 notification, tool_use("b1", "Bash"), tool_result("b1", "【guardrails/command】stopped")]
      expect(away?(idle: 700, records:)).to be true
    end
  end

  requirement "作業者の端末なら、hook away は、会話の発言を見ずに Mac の操作だけで判定する" do
    it "会話の発言を見ない" do
      old_mac_recent_speech = away?(idle: 700, records: [human("hello", 1)], worker: true)
      recent_mac_old_speech = away?(idle: 60, records: [human("hello", 20)], worker: true)
      missing_transcript = away?(idle: 700, worker: true, transcript: false)
      expect([old_mac_recent_speech, missing_transcript]).to all(be true)
      expect(recent_mac_old_speech).to be false
    end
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

end
