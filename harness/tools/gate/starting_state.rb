class StartingState < SpecMdWorld
  GATE = File.join(DOTFILES, "harness/tools/gate/gate")
  FAKE_GITLEAKS = "#!/bin/sh\necho broken >&2\nexit 2\n"
  SECRET_SAMPLE = "#!/bin/sh\necho 'TOKEN = \"#{FAKE_TOKEN}\"'\n"
  SECONDS = /(?<=\()\d+\.\d(?=秒\))/
  COMMIT_HASH = /(?<=コミットした: |start 時 |今 )\h{7}/

  def initialize(state)
    super()
    repo = git_repository("repo")
    state.grep(/\Aコミット済み/) { |line| _, file, count = line.split; write("repo/#{file}", content_of(file, count.to_s[/\d+/]&.to_i || 2)) }
    table = state.grep(/\A検査の表/).map { it.delete_prefix("検査の表").sub(/\A  /, "") }
    write("repo/.gate", table.join("\n") + "\n") unless table.empty?
    git(repo, "add", ".")
    git(repo, "commit", "-q", "-m", "first")
    FileUtils.ln_s(GATE, path("bin/gate"))
    write("bin/secret-sample", SECRET_SAMPLE, executable: true)
    write("bin/gitleaks", FAKE_GITLEAKS, executable: true) if state.any?(/\A故障  gitleaks/)
  end

  # 理由: 打つコマンドは repo の中で動かし、社外秘の語の一覧は空にする（作業者の環境の語で結果が変わらないように）
  def run(command, env: {}, chdir: path("repo"), input: nil) =
    super(command, env: { "CONFIDENTIAL_WORDS" => path("no-words") }.merge(env), chdir:, input:)

  private

  def content_of(file, rules)
    case file
    when /spec\.md\z/ then "# 部品\n\n" + (1..rules).map { "## 規則#{it}\n\n```console\n$ run #{it}\n```\n" }.join("\n")
    when /_spec\.rb\z/ then (1..rules).map { "requirement \"規則#{it}\" do\n  it(\"動く\") { }\nend\n" }.join
    else "#{File.basename(file)}\n"
    end
  end

  # 理由: コミットの番号と検査にかかった秒数は毎回変わるので、決まった印に置き換える
  def stderr_then_stdout(result) = super.map { it.gsub(COMMIT_HASH, "<hash>").gsub(SECONDS, "<秒>") }
end
