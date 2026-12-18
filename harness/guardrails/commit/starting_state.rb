class StartingState < SpecMdWorld
  GATE = File.join(DOTFILES, "harness/tools/gate/gate")
  HOOK = File.join(DOTFILES, "harness/guardrails/commit/hook")
  HOOK_LABEL = "【guardrails/commit】"
  GATE_OPEN = "開いている"
  INSIDE_REPO = "repo"
  WORKTREE = "worktree"
  GATE_FILE = ".gate"
  PRESENT = "ある"

  def initialize(state)
    super()
    settings = state.to_h { it.split(/\s{2,}/, 2) }
    committed_repository("repo", gate_file: settings[GATE_FILE] == PRESENT)
    committed_repository("other")
    open_gate if settings.fetch("gate") == GATE_OPEN
    @working_folder = working_folder_of(settings.fetch("作業場所"))
  end

  def judge(command)
    result = run_ruby(HOOK, input: { tool_input: { command: }, cwd: @working_folder }.to_json)
    [verdict_of(result, HOOK_LABEL), result.stderr]
  end

  private

  def working_folder_of(place)
    case place
    when INSIDE_REPO then path("repo")
    when WORKTREE
      git(path("repo"), "worktree", "add", "-q", path("worktree"), "-b", "side")
      path("worktree")
    else root
    end
  end

  def committed_repository(name, gate_file: false)
    git_repository(name)
    write("#{name}/a.txt", "a")
    write("#{name}/#{GATE_FILE}", "harness/** harness/doctor\n") if gate_file
    git(path(name), "add", ".")
    git(path(name), "commit", "-q", "-m", "first")
  end

  def open_gate
    result = run([GATE, "start", "step", "*", "--msg", "x"], chdir: path("repo"))
    raise "gate start failed: #{result.stderr}" unless result.success?
  end
end
