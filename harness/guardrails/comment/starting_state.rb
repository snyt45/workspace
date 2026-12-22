class StartingState < SpecMdWorld
  HOOK = File.join(DOTFILES, "harness/guardrails/hook")
  HOOK_LABEL = "【guardrails/comment】"
  EMPTY = "（空）"
  OTHER_SESSION = "（別の会話）"
  EDIT_LINE = /\A(?<tool>編集|書く) (?<file>[^:（]+)(?<other>#{OTHER_SESSION})?: (?<text>.*)\z/m

  def initialize(state)
    super()
    FileUtils.ln_s(HOOK, path("bin/hook"))
    state.each do |line|
      kind, file, text = line.split(/\s{2,}/, 3)
      raise "知らない状態: #{kind}" unless kind == "ファイル"

      write(file, unescape(text))
    end
  end

  def judge(command)
    edit = EDIT_LINE.match(command) or raise "読めない例: #{command}"
    result = run_ruby(HOOK, "comment", input: input_of(edit).to_json, env: { "TMPDIR" => root })
    return ["壊れた", result.output] unless result.success? && result.stderr.empty?

    result.json ? verdict_of_block(result.json) : ["通る", ""]
  end

  private

  def input_of(edit)
    text = edit[:text]
    tool_input, tool_response =
      if edit[:tool] == "編集"
        before, after = text.split(" → ", 2).map { text_of(it) }
        [{ "old_string" => before, "new_string" => after }, {}]
      else
        content, original = text.split(" ← ", 2)
        [{ "content" => unescape(content) }, { "originalFile" => original && unescape(original) }]
      end
    { "session_id" => edit[:other] ? "s2" : "s1", "tool_name" => edit[:tool] == "編集" ? "Edit" : "Write",
      "tool_input" => tool_input.merge("file_path" => path(edit[:file])), "tool_response" => tool_response }
  end

  def verdict_of_block(json)
    return ["壊れた", json.to_json] unless json["decision"] == "block" && json["reason"].start_with?(HOOK_LABEL)

    ["差し戻す", "#{json['reason']}\n#{json['systemMessage']}"]
  end

  def text_of(text) = text == EMPTY ? "" : unescape(text)
  def unescape(text) = text.gsub("\\n", "\n")
end
