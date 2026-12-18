class StartingState < SpecMdWorld
  HOOK = File.join(DOTFILES, "harness/guardrails/command/hook")
  HOOK_LABEL = "【guardrails/command】"
  NO_FILE = "（ファイルが無い）"

  def initialize(state)
    super()
    FileUtils.cp(HOOK, path("hook"))
    words = state.first.split(/\s+/, 2).last
    write("production-words", "#{words}\n") unless words == NO_FILE
  end

  def judge(command)
    result = run_ruby(path("hook"), input: { tool_input: { command: } }.to_json)
    [verdict_of(result, HOOK_LABEL), result.stderr]
  end
end
