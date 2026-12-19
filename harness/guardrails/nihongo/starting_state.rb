class StartingState < SpecMdWorld
  HOOK = File.join(DOTFILES, "harness/guardrails/nihongo/hook")
  HOOK_LABEL = "【guardrails/nihongo】"
  SECOND_TIME = "（続けて2回目）"
  EMPTY_REPLY = "（返答が空）"

  def initialize(state)
    super()
    raise "知らない状態: #{state.first}" unless state.empty?

    FileUtils.ln_s(HOOK, path("bin/hook"))
  end

  def judge(command)
    second_time = command.delete_prefix!(SECOND_TIME)
    result = run_ruby(HOOK, input: input_of(command, second_time).to_json)
    return ["壊れた", result.output] unless result.success? && result.stderr.empty? && one_line_without_escapes?(result.stdout)

    json = result.json
    json ? verdict_of_output(json) : ["通る", ""]
  end

  private

  def input_of(reply, second_time)
    input = { "last_assistant_message" => reply == EMPTY_REPLY ? nil : reply.gsub("\\n", "\n") }
    input["stop_hook_active"] = true if second_time
    input
  end

  def one_line_without_escapes?(stdout) = stdout.count("\n") <= 1 && !stdout.include?("\\u")

  def verdict_of_output(json)
    message = json.fetch("systemMessage")
    return ["壊れた", json.to_json] unless message.start_with?(HOOK_LABEL)

    verdict = json["decision"] == "block" ? "差し戻す" : "知らせて通る"
    [verdict, "#{message}\n#{json['reason']}"]
  end
end
