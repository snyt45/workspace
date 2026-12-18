class StartingState < SpecMdWorld
  GATE = File.join(DOTFILES, "harness/tools/gate/gate")
  HOOK = File.join(DOTFILES, "harness/guardrails/edit/hook")
  HOOK_LABEL = "【guardrails/edit】"
  FILES = %w[app/a.txt doc/readme.txt claude/.claude/settings.json]
  GATE_OPEN = "開いている"
  PATH_KEY = { "NotebookEdit" => "notebook_path" }

  def initialize(state)
    super()
    FileUtils.ln_s(HOOK, path("bin/hook"))
    rows = state.map { it.split(/\s{2,}/) }
    committed_repository("other")
    committed_repository("repo", rows)
    rows.each { apply(*it) }
  end

  def judge(command)
    tool, file = command.split(" ", 2)
    input = { tool_name: tool, tool_input: { PATH_KEY.fetch(tool, "file_path") => path(file) }, cwd: path("other") }
    result = run_ruby(HOOK, input: input.to_json)
    [verdict_of(result, HOOK_LABEL), result.stderr]
  end

  private

  def committed_repository(name, rows = [])
    git_repository(name)
    FILES.each { write("#{name}/#{it}", "#{it}\n") }
    write("#{name}/.gate", "harness/** harness/doctor\n") if rows.include?([".gate", "ある"])
    write("#{name}/.gitignore", rows.filter_map { it[1] if it[0] == ".gitignore" }.join("\n") + "\n") if rows.any? { it[0] == ".gitignore" }
    git(path(name), "add", ".")
    git(path(name), "commit", "-q", "-m", "first")
  end

  def apply(kind, value = nil, *rest)
    case kind
    when "gate" then open_gate(path("repo"), rest) if value == GATE_OPEN
    when "worktree" then git(path("repo"), "worktree", "add", "-q", path("worktree"), "-b", "side")
    when "除外" then File.write(path("repo/.git/info/exclude"), "#{value}\n", mode: "a")
    when "リンク" then link(value, rest.first)
    end
  end

  def open_gate(folder, globs)
    result = run([GATE, "start", "step", *globs, "--msg", "x"], chdir: folder)
    raise "gate start failed: #{result.stderr}" unless result.success?
  end

  def link(from, target)
    FileUtils.mkdir_p(File.dirname(path(from)))
    FileUtils.ln_s(path(target), path(from))
  end
end
