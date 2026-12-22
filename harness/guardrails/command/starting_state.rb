class StartingState < SpecMdWorld
  ROOT = File.join(DOTFILES, "harness/guardrails")
  HOOK_LABEL = "【guardrails/command】"
  NO_FILE = "（ファイルが無い）"
  COPIED = %w[hook lib/hook_cli.rb lib/result.rb command/cli.rb command/wide_rm.rb].freeze

  def initialize(state)
    super()
    COPIED.each do |file|
      FileUtils.mkdir_p(File.dirname(path(file)))
      FileUtils.cp(File.join(ROOT, file), path(file))
    end
    words = state.first.split(/\s+/, 2).last
    write("command/production-words", "#{words}\n") unless words == NO_FILE
  end

  def judge(command)
    result = run_ruby(path("hook"), "command", input: { tool_input: { command: } }.to_json)
    [verdict_of(result, HOOK_LABEL), result.stderr]
  end
end
