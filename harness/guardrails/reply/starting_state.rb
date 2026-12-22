class StartingState < SpecMdWorld
  HOOK = File.join(DOTFILES, "harness/guardrails/hook")
  HOOK_LABEL = "【guardrails/reply】"
  DEFAULTS = ["ユーザー  wt のテストを回して", "実行  mise run test  [test] ok wt 5/5"]
  SECOND_TIME = "（続けて2回目）"
  NO_REPLY_ITEM = "（返答の項目なし）"
  EMPTY_REPLY = "（返答が空）"
  MILLISECONDS = /\(\d+ms\)/

  def initialize(state)
    super()
    FileUtils.ln_s(HOOK, path("bin/hook"))
    @records = []
    (DEFAULTS + state).each { apply(*it.split(/\s{2,}/, 2)) }
    write("transcript.jsonl", @records.map { "#{JSON.generate(it)}\n" }.join)
  end

  def judge(command)
    second_time = command.delete_prefix!(SECOND_TIME)
    result = run_ruby(HOOK, "reply", input: input_of(command, second_time).to_json)
    json = result.json
    return ["壊れた", result.output] unless result.success? && result.stderr.empty? && one_line_without_escapes?(result.stdout)

    json ? verdict_of_output(json) : ["通る", ""]
  end

  private

  def input_of(reply, second_time)
    input = { "transcript_path" => path("transcript.jsonl") }
    input["last_assistant_message"] = reply == EMPTY_REPLY ? nil : reply.gsub("\\n", "\n") unless reply == NO_REPLY_ITEM
    input["stop_hook_active"] = true if second_time
    input
  end

  def one_line_without_escapes?(stdout) = stdout.count("\n") <= 1 && !stdout.include?("\\u")

  def verdict_of_output(json)
    message = json.fetch("systemMessage")
    return ["壊れた", json.to_json] unless message.start_with?(HOOK_LABEL)

    verdict = json["decision"] == "block" ? "差し戻す" : "知らせて通る"
    [verdict, "#{message}\n#{json['reason']}".gsub(MILLISECONDS, "(NNms)")]
  end

  def apply(kind, rest)
    case kind
    when "ユーザー" then @records << { "type" => "user", "message" => { "role" => "user", "content" => rest } }
    when "実行" then run_of("Bash", *rest.split(/\s{2,}/, 2))
    when "道具" then run_of(*rest.split(/\s{2,}/, 3))
    when "記録" then @records << JSON.parse(rest)
    else raise "知らない状態: #{kind}"
    end
  end

  def run_of(tool, command, output = "")
    id = "toolu_#{@records.size}"
    @records << { "type" => "assistant", "message" => { "content" => [{ "type" => "tool_use", "id" => id, "name" => tool, "input" => { "command" => command } }] } }
    @records << { "type" => "user", "message" => { "content" => [{ "type" => "tool_result", "tool_use_id" => id, "content" => output.gsub("\\n", "\n") }] } }
  end
end
