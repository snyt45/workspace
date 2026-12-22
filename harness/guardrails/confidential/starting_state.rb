class StartingState < SpecMdWorld
  FOLDER = File.join(DOTFILES, "harness/guardrails/confidential")
  HOOK = File.join(DOTFILES, "harness/guardrails/hook")
  HOOK_LABEL = "【guardrails/confidential】"
  KEY_PLACEHOLDER = "（鍵）"
  NO_WORDS = "（無い）"
  ASKED_ONCE = "（1回だけ答える）"
  FOUND = 1
  COMMIT_ID = /(?<![0-9a-f])[0-9a-f]{40}(?![0-9a-f])/
  WORK_FOLDER = "/work"
  COMMIT_MARK = "（コミット）"
  DEFAULTS = ["社内の語  社内コード名ゼウス", "公開  PRIVATE", "作業場所  repo"]

  def initialize(state)
    super()
    FileUtils.ln_s(File.join(FOLDER, "scan"), path("bin/scan"))
    FileUtils.ln_s(HOOK, path("bin/hook"))
    @repo = git_repository("repo")
    @without_gitleaks = false
    (DEFAULTS + state).each { apply(*it.split(/\s{2,}/, 3)) }
  end

  def command_env
    env = { "TMPDIR" => root, "CONFIDENTIAL_WORDS" => path("words") }
    @without_gitleaks ? env.merge("HOME" => root, "PATH" => "#{path('bin')}:/usr/bin:/bin") : env
  end

  def command_folder = @working_folder

  def steady(line) = line.gsub(root, WORK_FOLDER).gsub(COMMIT_ID, COMMIT_MARK)

  def failed?(result) = result.exit_code > FOUND

  def judge(command)
    result = run_ruby(HOOK, "confidential", input: { session_id: command, cwd: @working_folder, tool_input: { command: } }.to_json, env: command_env)
    return ["壊れた", result.output] unless result.success? && result.stderr.empty? && !result.output.include?(FAKE_TOKEN)

    verdict_of_output(result.json)
  end

  private

  def verdict_of_output(json)
    return ["通る", ""] if json.nil?

    decision = json["hookSpecificOutput"]
    return ["知らせて通る", json.fetch("systemMessage")] unless decision

    reason = decision.fetch("permissionDecisionReason")
    decision["permissionDecision"] == "deny" && reason.start_with?(HOOK_LABEL) ? ["止まる", reason] : ["壊れた", json.to_json]
  end

  def apply(kind, target, text = nil)
    case kind
    when "コミット" then commit_file(target, text)
    when "ステージ" then stage_file(target, text)
    when "作業ツリー" then write("repo/#{target}", content(text))
    when "上流" then with_upstream
    when "ブランチ" then git(@repo, "switch", "-q", "-c", target)
    when "公開" then visibility(target)
    when "社内の語" then write("words", target == NO_WORDS ? "" : "#{target}\n")
    when "gitleaks" then target == "無い" ? @without_gitleaks = true : fake_command("gitleaks", exit_code: 2)
    when "作業場所" then @working_folder = { "repo" => path("repo"), "repo の外" => root, "git ではないフォルダ" => folder("plain") }.fetch(target)
    else raise "知らない状態: #{kind}"
    end
  end

  def content(text) = text.gsub("\\n", "\n").gsub(KEY_PLACEHOLDER, FAKE_TOKEN) + "\n"

  def stage_file(file, text)
    write("repo/#{file}", content(text))
    git(@repo, "add", file)
  end

  def commit_file(file, text)
    stage_file(file, text)
    git(@repo, "commit", "-q", "-m", "x")
  end

  def with_upstream
    git(folder("remote.git"), "init", "-q", "--bare", "-b", "main")
    commit_file("README.md", "clean")
    git(@repo, "remote", "add", "origin", path("remote.git"))
    git(@repo, "push", "-q", "-u", "origin", "main")
  end

  def visibility(value)
    return fake_command("gh", exit_code: 1) if value == "不明"
    return fake_command("gh", replies: { "repo view" => %({"visibility":"#{value}"}) }) unless value.end_with?(ASKED_ONCE)

    write("bin/gh", "#!#{RbConfig.ruby}\nasked = File.join(__dir__, 'gh.asked')\nexit 1 if File.exist?(asked)\nFile.write(asked, '')\n" \
                    "puts '{\"visibility\":\"#{value.delete_suffix(ASKED_ONCE)}\"}'\n", executable: true)
  end
end
