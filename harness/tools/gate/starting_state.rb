class StartingState < SpecMdWorld
  GATE = File.join(DOTFILES, "harness/tools/gate/gate")
  CRITERIA = "criteria:\n- name: 価値がある\n  items:\n  - role: 初見レビュー\n    text: 目的を満たしている\n- name: 変更しやすい\n  items:\n  - role: 敵対的レビュー\n    text: 責務が分かれている\ndecision: 説明\n"
  PASSING_REVIEW = { findings: [], items: [{ criterion: "価値がある", item: "目的を満たしている", pass: true, evidence: { file: "app/a.txt", line: 1 } },
                                { criterion: "変更しやすい", item: "責務が分かれている", pass: true, evidence: { file: "app/a.txt", line: 1 } }],
                     decisions: [] }.to_json
  FAKE_REVIEW = "#!/bin/sh\nhere=$(dirname \"$0\")/..\necho \"$*\" > \"$here/review.args\"\necho \"$GATE_FILES\" > \"$here/review.files\"\necho \"$GATE_CHECKS\" > \"$here/review.checks\"\n" \
                "if [ -e \"$here/review.fail\" ]; then echo broken >&2; exit 1; fi\ncat \"$here/review.json\"\n"
  FAKE_GITLEAKS = "#!/bin/sh\necho broken >&2\nexit 2\n"
  SECRET_SAMPLE = "#!/bin/sh\necho 'TOKEN = \"#{FAKE_TOKEN}\"'\n"
  FAKE_PLAN_AI = "#!/bin/sh\nhere=$(dirname \"$0\")/..\ncat > \"$here/plan-review.prompt\"\nif [ -e \"$here/plan-review.fail\" ]; then echo broken >&2; exit 1; fi\ncat \"$here/plan-review.json\"\n"
  PLAN_TITLE = "fix: 入力を検証する"
  PLANS = { "app" => %w[app/**], "clock" => %w[parts/clock/**], "parts" => %w[parts/**], "legacy" => %w[parts/legacy/**], "shared" => %w[doc doc/** shared/**], "doc" => %w[doc/**] }
  SECONDS = /(?<=\()\d+\.\d(?=秒\))/
  COMMIT_HASH = /(?<=コミットした: |start 時 |今 )\h{7}|\A\h{7}(?=  )/

  def initialize(state)
    super()
    repo = git_repository("repo")
    state.grep(/\Aコミット済み/) { |line| _, file, count = line.split; write("repo/#{file}", content_of(file, count.to_s[/\d+/]&.to_i || 2)) }
    table = state.grep(/\A検査の表/).map { it.delete_prefix("検査の表").sub(/\A  /, "") }
    write("repo/.gate", table.join("\n") + "\n") unless table.empty?
    git(repo, "add", ".")
    git(repo, "commit", "-q", "-m", "first")
    FileUtils.ln_s(GATE, path("bin/gate"))
    write("criteria.yml", CRITERIA)
    write("bin/fake-review", FAKE_REVIEW, executable: true)
    write("review.json", state.grep(/\Aレビュー  /).last.to_s.sub(/\Aレビュー  /, "").then { it.empty? ? PASSING_REVIEW : it })
    write("review.fail", "") if state.any?(/\Aレビュー失敗/)
    write("bin/fake-plan-ai", FAKE_PLAN_AI, executable: true)
    write("plan-review.json", state.grep(/\A計画のレビュー  /).last.to_s.sub(/\A計画のレビュー  /, "").then { it.empty? ? '{"findings":[]}' : it })
    write("plan-review.fail", "") if state.any?(/\A計画のレビュー失敗/)
    PLANS.each { |name, scope| write("#{name}.yml", plan_yaml(PLAN_TITLE, scope)) }
    write("bin/secret-sample", SECRET_SAMPLE, executable: true)
    write("bin/gitleaks", FAKE_GITLEAKS, executable: true) if state.any?(/\A故障  gitleaks/)
  end

  # 理由: 打つコマンドは repo の中で動かし、社外秘の語の一覧は空にする（作業者の環境の語で結果が変わらないように）
  def command_folder = path("repo")
  def command_env = { "CONFIDENTIAL_WORDS" => path("no-words"), "GATE_CRITERIA" => path("criteria.yml"), "REVIEW_AI" => path("bin/fake-plan-ai") }

  # 理由: コミットの番号と検査にかかった秒数は毎回変わるので、決まった印に置き換える
  def steady(line) = line.gsub(COMMIT_HASH, "<hash>").gsub(/(?<=--base )\h{40}/, "<hash>").gsub(SECONDS, "<秒>").gsub(root, "<場所>")

  private

  def plan_yaml(title, scope) = "title: \"#{title}\"\npurpose: 目的\nscope:\n#{scope.map { "  - #{it}" }.join("\n")}\nspec:\n  - 仕様\ndesign:\n  - 設計\n"

  def content_of(file, rules)
    case file
    when /spec\.md\z/ then "# 部品\n\n" + (1..rules).map { "## 規則#{it}\n\n```console\n$ run #{it}\n```\n" }.join("\n")
    when /_spec\.rb\z/ then (1..rules).map { "requirement \"規則#{it}\" do\n  it(\"動く\") { }\nend\n" }.join
    else "#{File.basename(file)}\n"
    end
  end
end
