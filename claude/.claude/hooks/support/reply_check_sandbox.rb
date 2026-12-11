require "json"
require "tmpdir"
require "fileutils"
require_relative "hook_runner"

class ReplyCheckSandbox
  HOOK = File.expand_path("../reply_check/reply_check.rb", __dir__)
  FAILURE_LINE = /\A- (\S+): (.*)\z/.freeze

  Verdicts = Struct.new(:score, :failures)

  attr_reader :transcript_path

  def initialize
    @folder = Dir.mktmpdir("reply_check")
    @transcript_path = File.join(@folder, "transcript.jsonl")
    records
  end

  def remove
    FileUtils.remove_entry(@folder)
  end

  def records(*records)
    File.write(@transcript_path, records.map { |record| "#{JSON.generate(record)}\n" }.join)
  end

  def user_says(text)
    { "type" => "user", "message" => { "role" => "user", "content" => text } }
  end

  def tool_use(id, name, input)
    { "type" => "assistant", "message" => { "content" => [{ "type" => "tool_use", "id" => id, "name" => name, "input" => input }] } }
  end

  def tool_result(id, content)
    { "type" => "user", "message" => { "content" => [{ "type" => "tool_result", "tool_use_id" => id, "content" => content }] } }
  end

  def bash_run(id, command, output)
    [tool_use(id, "Bash", { "command" => command }), tool_result(id, output)]
  end

  def reply_check(reply, **extra)
    HookRunner.run(HOOK, { "transcript_path" => @transcript_path, "last_assistant_message" => reply }.merge(stringify(extra)))
  end

  def reply_check_without_reply
    HookRunner.run(HOOK, "transcript_path" => @transcript_path)
  end

  def run_with_stdin(stdin, *args)
    stdout, stderr, status = Open3.capture3(HookRunner::RUBY, HOOK, *args, stdin_data: stdin)
    HookRunner::Result.new(stdout, stderr, status.exitstatus)
  end

  # 例: "【hook reply_check】check 1/1 (12ms) ✓" → "【hook reply_check】check 1/1 (NNms) ✓"
  def without_time(text)
    text.gsub(/\(\d+ms\)/, "(NNms)")
  end

  def json_without_time(result)
    json = result.json
    json && json.map { |key, value| [key, without_time(value)] }.to_h
  end

  # 例: Verdicts.new("1/2", [["根拠なし", "lint も確認しました。"]])
  def verdicts(reply)
    json = reply_check(reply).json
    return Verdicts.new(nil, []) unless json
    score = json["systemMessage"][/check (\d+\/\d+)/, 1]
    Verdicts.new(score, failures_in(json["reason"] || json["systemMessage"]))
  end

  private

  def failures_in(text)
    text.split("\n").map { |line| FAILURE_LINE.match(line) }.compact.map(&:captures)
  end

  def stringify(extra)
    extra.map { |key, value| [key.to_s, value] }.to_h
  end
end
