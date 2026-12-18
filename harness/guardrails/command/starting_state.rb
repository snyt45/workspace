class StartingState < SpecMdWorld
  HOOK = File.join(DOTFILES, "harness/guardrails/command/hook")
  HOOK_LABEL = "【guardrails/command】"
  STOPPED = 2
  PASSED = 0
  NO_FILE = "（ファイルが無い）"

  def initialize(state)
    super()
    FileUtils.cp(HOOK, path("hook"))
    words = state.first.split(/\s+/, 2).last
    write("production-words", "#{words}\n") unless words == NO_FILE
  end

  def judge(command)
    result = run_ruby(path("hook"), input: { tool_input: { command: } }.to_json)
    [verdict_of(result), result.stderr]
  end

  private

  def verdict_of(result)
    if result.exit_code == STOPPED && result.stderr.start_with?(HOOK_LABEL) then "止まる"
    elsif result.exit_code == PASSED && result.stderr.empty? then "通る"
    else "壊れた"
    end
  end
end
