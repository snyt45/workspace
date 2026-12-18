class StartingState < SpecMdWorld
  GATE = File.join(DOTFILES, "harness/tools/gate/gate")
  HOOK = File.join(DOTFILES, "harness/guardrails/commit/hook")
  HOOK_LABEL = "【guardrails/commit】"
  GATE_OPEN = "開いている"
  INSIDE_REPO = "repo"

  def initialize(state)
    super()
    settings = state.to_h { it.split(/\s{2,}/, 2) }
    committed_repository("repo")
    committed_repository("other")
    open_gate if settings.fetch("gate") == GATE_OPEN
    @working_folder = settings.fetch("作業場所") == INSIDE_REPO ? path("repo") : root
  end

  def judge(command)
    result = run_ruby(HOOK, input: { tool_input: { command: }, cwd: @working_folder }.to_json)
    [verdict_of(result, HOOK_LABEL), result.stderr]
  end

  private

  def committed_repository(name)
    git_repository(name)
    write("#{name}/a.txt", "a")
    git(path(name), "add", ".")
    git(path(name), "commit", "-q", "-m", "first")
  end

  def open_gate
    result = run([GATE, "start", "step", "*", "--msg", "x"], chdir: path("repo"))
    raise "gate start failed: #{result.stderr}" unless result.success?
  end
end
