class StartingState < SpecMdWorld
  GATE = File.join(DOTFILES, "harness/tools/gate/gate")
  HOOK = File.join(DOTFILES, "harness/guardrails/hook")
  HOOK_LABEL = "【guardrails/commit】"
  GATE_OPEN = "開いている"
  FAKE_PLAN_AI = "#!/bin/sh\ncat > /dev/null\necho '{\"findings\":[]}'\n"
  INSIDE_REPO = "repo"
  WORKTREE = "worktree"
  GATE_FILE = ".gate"
  PRESENT = "ある"
  EDIT_TOOLS = %w[Edit Write NotebookEdit]
  PATH_KEY = { "NotebookEdit" => "notebook_path" }

  def initialize(state)
    super()
    settings = state.to_h { it.split(/\s{2,}/, 2) }
    committed_repository("repo", gate_file: settings[GATE_FILE] == PRESENT)
    committed_repository("other")
    add_origin("repo")
    git(path("repo"), "checkout", "-q", "-b", settings["ブランチ"]) if settings["ブランチ"]
    settings.fetch("未送信", "0").to_i.times { |number| git(path("repo"), "commit", "-q", "--allow-empty", "-m", "未送信#{number}") }
    commit_parts_lines(settings["parts.yml"].to_i) if settings["parts.yml"]
    open_gate if settings.fetch("gate") == GATE_OPEN
    link(*settings["リンク"].split(/\s{2,}/)) if settings["リンク"]
    @working_folder = working_folder_of(settings.fetch("作業場所"))
  end

  def judge(command)
    tool, file = command.split(" ", 2)
    return judge_written(tool, file) if EDIT_TOOLS.include?(tool)

    result = run_ruby(HOOK, "commit", input: { tool_input: { command: }, cwd: @working_folder }.to_json)
    ask = result.json&.dig("hookSpecificOutput", "permissionDecisionReason")
    return ["確認を出す", ask] if ask&.start_with?(HOOK_LABEL) && result.success?

    [verdict_of(result, HOOK_LABEL), result.stderr]
  end

  def judge_written(tool, file)
    input = { tool_name: tool, tool_input: { PATH_KEY.fetch(tool, "file_path") => path(file) }, cwd: @working_folder }
    result = run_ruby(HOOK, "commit", input: input.to_json)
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

  def add_origin(name)
    git(path, "init", "-q", "--bare", "-b", "main", "origin.git")
    git(path(name), "remote", "add", "origin", path("origin.git"))
    git(path(name), "push", "-q", "origin", "main")
    git(path(name), "remote", "set-head", "origin", "main")
  end

  def commit_parts_lines(count)
    write("repo/harness/parts.yml", (1..count).map { "key#{it}: #{it}\n" }.join)
    git(path("repo"), "add", "harness/parts.yml")
    git(path("repo"), "commit", "-q", "-m", "parts.yml")
  end

  def link(from, target)
    FileUtils.mkdir_p(File.dirname(path(from)))
    FileUtils.ln_s(path(target), path(from))
  end

  def open_gate
    write("plan.yml", "title: step\npurpose: x\nscope:\n  - \"**\"\nspec:\n  - x\ndesign:\n  - x\n")
    write("bin/fake-plan-ai", FAKE_PLAN_AI, executable: true)
    result = run([GATE, "start", path("plan.yml")], chdir: path("repo"), env: { "REVIEW_AI" => path("bin/fake-plan-ai") })
    raise "gate start failed: #{result.stderr}" unless result.success?
  end
end
