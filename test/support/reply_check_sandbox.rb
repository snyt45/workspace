require "json"
require_relative "sandbox"

class ReplyCheckSandbox < Sandbox
  HOOK = File.join(DOTFILES, "claude/.claude/hooks/reply_check/reply_check.rb")
  FAILURE_LINE = /\A- (\S+): (.*)\z/

  Verdicts = Data.define(:score, :failures)

  def initialize
    super
    records
  end

  def records(*records) = write("transcript.jsonl", records.map { "#{JSON.generate(it)}\n" }.join)
  def user_says(text) = { "type" => "user", "message" => { "role" => "user", "content" => text } }

  def tool_use(id, name, input)
    { "type" => "assistant", "message" => { "content" => [{ "type" => "tool_use", "id" => id, "name" => name, "input" => input }] } }
  end

  def tool_result(id, content)
    { "type" => "user", "message" => { "content" => [{ "type" => "tool_result", "tool_use_id" => id, "content" => content }] } }
  end

  def bash_run(id, command, output) = [tool_use(id, "Bash", { "command" => command }), tool_result(id, output)]

  def reply_check(reply, **extra)
    input = { "transcript_path" => path("transcript.jsonl"), "last_assistant_message" => reply }
    run_ruby(HOOK, input: input.merge(extra.transform_keys(&:to_s)).to_json)
  end

  def reply_check_without_reply = run_ruby(HOOK, input: { "transcript_path" => path("transcript.jsonl") }.to_json)
  def run_with_stdin(stdin, *args) = run_ruby(HOOK, *args, input: stdin)

  # 例: "【hook reply_check】check 1/1 (12ms) ✓" → "【hook reply_check】check 1/1 (NNms) ✓"
  def json_without_time(result)
    result.json&.transform_values { it.gsub(/\(\d+ms\)/, "(NNms)") }
  end

  # 例: Verdicts.new("1/2", [["根拠なし", "lint も確認しました。"]])
  def verdicts(reply)
    json = reply_check(reply).json
    return Verdicts.new(nil, []) unless json
    score = json["systemMessage"][/check (\d+\/\d+)/, 1]
    failures = (json["reason"] || json["systemMessage"]).split("\n").filter_map { FAILURE_LINE.match(it) }
    Verdicts.new(score, failures.map(&:captures))
  end
end
