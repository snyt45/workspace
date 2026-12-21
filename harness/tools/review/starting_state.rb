class StartingState < SpecMdWorld
  CHECK_COMMENTS = File.join(DOTFILES, "harness/tools/review/check-comments")
  REVIEW = File.join(DOTFILES, "harness/tools/review/review")
  REVIEW_PLAN = File.join(DOTFILES, "harness/tools/review/review-plan")
  MEASURE = File.join(DOTFILES, "harness/tools/review/samples/measure")
  ROLES = { "初見" => "first", "敵対的" => "adversarial", "判定" => "judge", "確かめ" => "confirm", "結び付け" => "match", "計画" => "plan" }
  CRITERIA = "criteria:\n- name: 価値がある\n  items:\n  - role: 初見レビュー\n    text: 目的を満たしている\n  - role: 検査\n    text: 検査で見る項目\n- name: 変更しやすい\n  items:\n  - role: 敵対的レビュー\n    text: 責務が分かれている\n- name: 信用できる\n  items:\n  - role: 今ある reply の hook\n    text: hook で見る項目\ndecision: 説明\n"
  PLAN = "## 目的\n入力を直す\n\n## 完了条件\n空が弾かれる\n\n## 設計方針\n既存に足す\n"
  PASSING_JUDGE = { items: [{ criterion: "価値がある", item: "目的を満たしている", pass: true, evidence: { file: "app/a.rb", line: 1 } },
                            { criterion: "変更しやすい", item: "責務が分かれている", pass: true, evidence: { file: "app/a.rb", line: 1 } }] }.to_json
  EMPTY_FINDINGS = { findings: [] }.to_json
  NO_DECISIONS = { decisions: [] }.to_json
  NO_MATCHES = { matches: [] }.to_json
  FAKE_AI = "#!#{RbConfig.ruby}\n" + <<~'RUBY'
    prompt = STDIN.read
    names = { "初見レビュー" => "first", "敵対的レビュー" => "adversarial", "受け入れ判定" => "judge", "指摘の確かめ" => "confirm", "結び付け" => "match", "計画のレビュー" => "plan" }
    role = names.find { |name, _| prompt.include?("# 役: #{name}") }&.last or exit 3
    folder = File.join(__dir__, "..", "ai")
    File.write(File.join(folder, "#{role}.prompt"), prompt)
    if File.exist?(File.join(folder, "#{role}.fail"))
      warn "boom"
      exit 1
    end
    sleep 10 if File.exist?(File.join(folder, "#{role}.slow"))
    print File.read(File.join(folder, "#{role}.json"))
  RUBY

  def initialize(state)
    super()
    repo = git_repository("repo")
    state.grep(/\Aコミット済み/) { |line| _, file, text = line.split(/\s+/, 3); write("repo/#{file}", text.to_s.gsub("\\n", "\n")) }
    git(repo, "add", ".")
    git(repo, "commit", "-q", "-m", "first")
    FileUtils.ln_s(CHECK_COMMENTS, path("bin/check-comments"))
    FileUtils.ln_s(REVIEW, path("bin/review"))
    FileUtils.ln_s(REVIEW_PLAN, path("bin/review-plan"))
    FileUtils.ln_s(MEASURE, path("bin/measure"))
    write("criteria.yml", CRITERIA)
    write("plan.md", PLAN)
    write("bin/fake-ai", FAKE_AI, executable: true)
    ROLES.each_value { |role| write("ai/#{role}.json", { "judge" => PASSING_JUDGE, "confirm" => NO_DECISIONS, "match" => NO_MATCHES }.fetch(role, EMPTY_FINDINGS)) }
    state.grep(/\A(#{ROLES.keys.join("|")})  /) { |line| name, json = line.split(/\s{2,}/, 2); write("ai/#{ROLES.fetch(name)}.json", json.gsub("\\n", "\n")) }
    state.grep(/\A(失敗|遅い)  /) { |line| kind, name = line.split(/\s{2,}/, 2); write("ai/#{ROLES.fetch(name)}.#{kind == '失敗' ? 'fail' : 'slow'}", "") }
  end

  def command_folder = path("repo")
  def command_env = { "GATE_FILES" => nil, "REVIEW_AI" => path("bin/fake-ai"), "REVIEW_AI_TIMEOUT_SECONDS" => "1", "MEASURE_AI" => path("bin/fake-ai"), "MEASURE_AI_TIMEOUT_SECONDS" => "1" }
  def steady(line) = line.gsub(root, "<場所>").gsub(/\d+\.\ds\b/, "<秒>")
end
