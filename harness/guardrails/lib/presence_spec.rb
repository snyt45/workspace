require "time"
require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"
require_relative "presence"

RSpec.part do
  NOW = Time.utc(2026, 12, 31, 12, 0, 0)

  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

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

  def away?(idle:, records: [], worker: false, transcript: true, ioreg: :ok)
    if ioreg == :fail
      sandbox.fake_command("ioreg", exit_code: 1)
    else
      sandbox.fake_command("ioreg", replies: { "-c IOHIDSystem" => %("HIDIdleTime" = #{idle * 1_000_000_000}\n) })
    end
    path = sandbox.path(transcript ? "transcript.jsonl" : "missing-transcript.jsonl")
    sandbox.write("transcript.jsonl", records.map { "#{JSON.generate(it)}\n" }.join) if transcript
    sandbox.fake_command("hc", replies: { "get T1 --json" => JSON.generate("labels" => { "lead" => "T0" }) }) if worker
    env = { "PATH" => "#{sandbox.path('bin')}:#{ENV['PATH']}", "HC_TERMINAL_ID" => worker ? "T1" : nil }
    with_env(env) { Presence.new({ transcript_path: path }, now: NOW).away? }
  end

  requirement "Mac の操作と会話の発言がどちらも10分以上前なら、presence は、ユーザーがいないと判定する" do
    it "いないと判定する" do
      records = [human("hello", 20), { type: "user", origin: { kind: "human" }, message: { content: [{ type: "text", text: "old" }] }, timestamp: at(30) }]
      expect(away?(idle: 700, records:)).to be true
    end
  end

  requirement "Mac の操作か会話の発言が10分以内にあるなら、presence は、ユーザーがいると判定する" do
    it "いると判定する" do
      recent_idle = away?(idle: 60, records: [human("hello", 20)])
      recent_speech = away?(idle: 700, records: [human("hello", 5)])
      queued = away?(idle: 700, records: [queued_command("continue", "human", 5)])
      answer = away?(idle: 700, records: [tool_use("q1", "AskUserQuestion"), tool_result("q1", "yes")])
      expect([recent_idle, recent_speech, queued, answer]).to all(be false)
    end
  end

  requirement "10分以内の記録がほかの端末の連絡と知らせと差し戻しだけなら、presence は、ユーザーの発言に数えない" do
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

  requirement "作業者の端末なら、presence は、会話の発言を見ずに Mac の操作だけで判定する" do
    it "会話の発言を見ない" do
      old_mac_recent_speech = away?(idle: 700, records: [human("hello", 1)], worker: true)
      recent_mac_old_speech = away?(idle: 60, records: [human("hello", 20)], worker: true)
      missing_transcript = away?(idle: 700, worker: true, transcript: false)
      expect([old_mac_recent_speech, missing_transcript]).to all(be true)
      expect(recent_mac_old_speech).to be false
    end
  end
end
