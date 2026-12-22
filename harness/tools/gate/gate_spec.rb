require "json"
require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"
require_relative "state"
require_relative "records"
require_relative "repo"
require_relative "context"
require_relative "merge"
class GateWorld < Sandbox
  GATE = File.join(DOTFILES, "harness/tools/gate/gate")
  ROLE_MARKERS = %w[first adversarial confirm plan].to_h { |role| [File.readlines(File.join(DOTFILES, "harness/tools/review/prompts/#{role}.md"), chomp: true).first, role] }
  FILES = %w[app/a.txt app/b.txt app/c.txt doc/readme.txt parts/clock/clock parts/clock/spec.md parts/old/spec.md]
  SCOPES = { "app.yml" => %w[app/**], "parts.yml" => %w[parts/**], "shared.yml" => %w[doc doc/** shared/**], "doc.yml" => %w[doc/**] }
  TITLE = "fix: 入力を検証する"
  PURPOSE = "目的"
  attr_accessor :without_gitleaks
  def initialize
    super
    repo = git_repository("repo")
    FILES.each { write("repo/#{it}", content_of(it)) }
    git(repo, "add", ".")
    git(repo, "commit", "-q", "-m", "first")
    fake_claude("fake-claude", roles: ROLE_MARKERS)
    write("ai/first.json", { findings: [] }.to_json)
    write("ai/adversarial.json", { findings: [] }.to_json)
    write("ai/confirm.json", { decisions: [] }.to_json)
    write("ai/plan.json", { findings: [] }.to_json)
    SCOPES.each_key { plan(it) }
  end
  def repo = path("repo")
  def plan(name = "app.yml", **changes)
    fields = { title: TITLE, purpose: PURPOSE, scope: SCOPES.fetch(name), spec: "仕様", design: "設計" }.merge(changes)
    write(name, "title: \"#{fields[:title]}\"\npurpose: #{fields[:purpose]}\nscope:\n#{fields[:scope].map { "  - #{it}" }.join("\n")}\nspec:\n  - #{fields[:spec]}\ndesign:\n  - #{fields[:design]}\n")
  end
  def review_fails!
    write("ai/first.json", { findings: [{ file: "app/a.txt", line: 1, text: "読めない" }] }.to_json)
    write("ai/confirm.json", { decisions: [{ finding: "F1", scene: "読む", trace: [{ file: "app/a.txt", line: 1, quote: "changed" }], reason: "目的に反する", required: true }] }.to_json)
  end
  def plan_answers(answer) = write("ai/plan.json", answer.to_json)
  def rewrite_during_claude(file, text)
    script = File.read(path("bin/fake-claude"))
    rewrite = "File.write(#{File.join(repo, file).inspect}, #{text.inspect})"
    write("bin/fake-claude", script.sub("\n", "\n#{rewrite}\n"), executable: true)
  end
  def env
    path_env = @without_gitleaks ? [path("bin"), "/usr/bin", "/bin"].join(":") : "#{path('bin')}:#{ENV['PATH']}"
    { "PATH" => path_env, "CONFIDENTIAL_WORDS" => path("no-words"), "REVIEW_AI" => path("bin/fake-claude"), "REVIEW_AI_TIMEOUT_SECONDS" => "60", "GATE_FILES" => nil }
  end
  def gate(*args, at: repo) = run([GATE, *args], env:, chdir: at)
  private
  def content_of(file)
    return "# 部品\n\n" + (1..2).map { "## 規則#{it}\n\n```console\n$ run #{it}\n```\n" }.join("\n") if file.end_with?("spec.md")
    "#{File.basename(file)}\n"
  end
end
RSpec.part do
  let(:world) { GateWorld.new }
  after { world.cleanup }
  def repo = world.repo
  def state_path = File.join(repo, ".git/gate.json")
  def attempts = JSON.parse(File.read(state_path))["attempts"]
  def merge_log = File.join(repo, ".git/gate/merge.log")
  def prepare_merge
    world.write("repo/harness/test/run", "#!/bin/sh\necho harness >> ../ran\ntest ! -e ../fail || { echo \"1 spec failed\"; echo \"failed parts: gate\"; exit 1; }\n", executable: true)
    world.write("repo/scripts/run_tests.rb", "#!/bin/sh\necho scripts >> ../ran\ngit commit -q --allow-empty -m untested\n", executable: true)
    world.write("bin/wt", "#!/bin/sh\necho \"$*\" >> ../wt.ran\ntest ! -e ../fail-wt || { echo \"wt: there are uncommitted changes\"; exit 1; }\n", executable: true)
    world.write("repo/.gate", "@merge harness/test/run\n@merge scripts/run_tests.rb\n@cleanup wt rm\n")
    world.git(repo, "add", "harness", "scripts", ".gate")
    world.git(repo, "commit", "-q", "-m", "tests")
  end
  requirement "gate は、start で計画を開き、範囲の外の前からの変更は持ち込みとして残し、範囲の中の変更は対象にする" do
    it "開いて、範囲の中だけをコミットする" do
      world.write("repo/doc/readme.txt", "memo\n")
      world.write("repo/memo.txt", "memo\n")
      world.write("repo/app/b.txt", "early\n")
      started = world.gate("start", "../app.yml")
      expect(started.exit_code).to eq 0
      expect(started.stdout).to include(GateWorld::TITLE, "app/**", "doc/readme.txt", "memo.txt")
      expect(world.gate("check").exit_code).to eq 0
      expect(world.gate("ok").exit_code).to eq 0
      expect(world.git(repo, "show", "--name-only", "--format=")).to eq "app/b.txt"
      expect(world.git(repo, "status", "--short")).to include("doc/readme.txt", "memo.txt")
    end
  end
  requirement "gate は、計画のキーが足りないか使い方が違うと、開かない" do
    it "開かずに終わる" do
      world.write("app.yml", "title: 題\npurpose: \"\"\nscope: app/**\n")
      bad = world.gate("start", "../app.yml")
      missing = world.gate("start", "../none.yml")
      usage = world.gate("start")
      expect([bad.exit_code, missing.exit_code, usage.exit_code]).to eq [1, 1, 1]
      expect(bad.stderr).to include("purpose", "scope", "spec", "design")
      expect(missing.stderr).to include("none.yml")
      expect(File.exist?(state_path)).to be false
    end
  end
  requirement "gate は、題や目的や仕様の文が崩れた計画では、開かずに、欄と理由を出す" do
    it "開かずに終わる" do
      world.plan("app.yml", title: "あ" * 31)
      result = world.gate("start", "../app.yml")
      expect(result.exit_code).to eq 1
      expect(result.stderr).to include("title (over 30 chars)")
      expect(File.exist?(state_path)).to be false
    end
    it "仕様の文の番号を出す" do
      world.plan("app.yml", spec: "検証の結果を返し、それを保存する")
      result = world.gate("start", "../app.yml")
      expect(result.exit_code).to eq 1
      expect(result.stderr).to include("spec 1 (has a pointing word: それ)")
      expect(File.exist?(state_path)).to be false
    end
  end
  requirement "gate は、開いている間は2つ目の start を断り、開いていない間は check と ok を断る" do
    it "断る" do
      expect(world.gate("start", "../app.yml").exit_code).to eq 0
      again = world.gate("start", "../doc.yml")
      expect(again.exit_code).to eq 1
      expect(again.stderr).to include(GateWorld::TITLE)
      expect(world.gate("abort").exit_code).to eq 0
      expect([world.gate("check").exit_code, world.gate("ok").exit_code]).to eq [1, 1]
      expect(File.exist?(state_path)).to be false
    end
  end
  requirement "gate は、start の計画のレビューで必須の指摘か実行の失敗を見つけると、開かない" do
    it "開かない" do
      world.plan_answers(findings: [{ place: "仕様 1", text: "何を見れば満たしたか分からない", required: true, reason: "できたかを決められない", evidence: "計画 仕様 1" }])
      required = world.gate("start", "../app.yml")
      expect(required.exit_code).to eq 1
      expect(required.stderr).to include("仕様 1", "何を見れば満たしたか分からない", "できたかを決められない")
      expect(File.exist?(state_path)).to be false
      world.write("ai/plan.fail", "broken")
      broken = world.gate("start", "../app.yml")
      expect(broken.exit_code).to eq 1
      expect(broken.stderr).to include("broken")
      expect(File.exist?(state_path)).to be false
    end
  end
  requirement "gate は、start で計画の任意の指摘を1件1行で出して開く" do
    it "出して開く" do
      world.plan_answers(findings: [
        { place: "仕様 2", text: "境界の値が決まっていない", required: false, reason: "細部", evidence: "計画 仕様 2" },
        { place: "仕様 3", text: "無い時の扱いが決まっていない", required: false, reason: "細部", evidence: "計画 仕様 3" },
      ])
      result = world.gate("start", "../app.yml")
      expect(result.exit_code).to eq 0
      lines = result.stdout.lines
      expect(lines.find { it.include?("境界の値が決まっていない") }).to include("仕様 2", "細部")
      expect(lines.find { it.include?("無い時の扱いが決まっていない") }).to include("仕様 3", "細部")
      expect(File.exist?(state_path)).to be true
    end
  end
  requirement "gate は、start の打ち直しで前の計画レビューの指摘の直り具合を出し、直っていなければ開かない" do
    it "直り具合を出して開く" do
      world.plan("app.yml", spec: "前")
      world.plan_answers(findings: [{ place: "仕様 1", text: "甲", required: true, reason: "r", evidence: "e" }])
      expect(world.gate("start", "../app.yml").exit_code).to eq 1
      world.plan("app.yml", spec: "後")
      world.plan_answers(findings: [], previous: [{ finding: "F1", fixed: false, reason: "残る" }])
      not_fixed = world.gate("start", "../app.yml")
      expect(not_fixed.exit_code).to eq 1
      expect(not_fixed.stderr).to include("仕様 1", "甲", "残る")
      expect(File.exist?(state_path)).to be false
      world.plan("app.yml", spec: "後2")
      world.plan_answers(findings: [], previous: [{ finding: "F1", fixed: true, reason: "直した" }])
      fixed = world.gate("start", "../app.yml")
      expect(fixed.exit_code).to eq 0
      expect(fixed.stdout).to include("仕様 1", "甲")
      expect(File.exist?(state_path)).to be true
    end
  end
  requirement "gate は、不合格が3回になると check を断り、題・目的・仕様が変わるまで数え直さない" do
    it "数え直す" do
      world.review_fails!
      world.gate("start", "../app.yml")
      world.write("repo/app/a.txt", "changed\n")
      3.times { expect(world.gate("check").exit_code).to eq 1 }
      fourth = world.gate("check")
      expect([fourth.exit_code, attempts.size]).to eq [1, 3]
      world.gate("abort")
      world.gate("start", "../app.yml")
      expect([world.gate("check").exit_code, attempts.size]).to eq [1, 0]
      world.gate("abort")
      world.plan("app.yml", spec: "別の仕様")
      expect(world.gate("start", "../app.yml").exit_code).to eq 0
      expect([world.gate("check").exit_code, attempts.size]).to eq [1, 1]
    end
  end
  requirement "gate は、.gate の glob に当たる変更だけの検査を、対象を GATE_FILES に渡して走らせる" do
    it "走らせる" do
      world.plan("app.yml", scope: %w[app/** doc/**])
      world.write("repo/.gate", "app/** test \"$GATE_FILES\" = app/a.txt\napp/** test ! -f app/broke || { echo 検査失敗; exit 1; }\ndoc/** false\n")
      world.gate("start", "../app.yml")
      world.write("repo/app/a.txt", "changed\n")
      expect(world.gate("check").exit_code).to eq 0
      world.write("repo/app/broke", "")
      broken = world.gate("check")
      expect(broken.exit_code).to eq 1
      expect(broken.output).to include("検査失敗")
    end
  end
  requirement "gate は、ok でコミットすると記録を残し、gate log で新しい順とコミットごとの画面を出し、worktree を消しても読める" do
    it "記録を出し直す" do
      world.write("repo/.gate", "app/** test -f app/fixed || { echo 失敗の中身; exit 1; }\n")
      world.gate("start", "../app.yml")
      world.write("repo/app/a.txt", "changed\n")
      expect(world.gate("check").output).to include("失敗の中身")
      world.write("repo/app/fixed", "")
      expect(world.gate("check").exit_code).to eq 0
      expect(world.gate("ok").exit_code).to eq 0
      first_hash = world.git(repo, "rev-parse", "--short", "HEAD")
      world.gate("start", "../app.yml")
      world.write("repo/app/a.txt", "changed again\n")
      expect(world.gate("check").exit_code).to eq 0
      expect(world.gate("ok").exit_code).to eq 0
      second_hash = world.git(repo, "rev-parse", "--short", "HEAD")
      log = world.gate("log")
      expect(log.exit_code).to eq 0
      rows = log.stdout.lines
      expect(rows.find { it.include?(second_hash) }).to include(GateWorld::TITLE)
      expect(rows.find { it.include?(first_hash) }).to include(GateWorld::TITLE)
      expect(rows.index { it.include?(second_hash) }).to be < rows.index { it.include?(first_hash) }
      replay = world.gate("log", first_hash)
      expect(replay.exit_code).to eq 0
      expect(replay.stdout).to include("失敗の中身", "app/fixed")
      expect(world.gate("log", "0000000").exit_code).to eq 1
    end
    it "worktree を消してから読む" do
      side = world.path("side")
      world.git(repo, "worktree", "add", "-q", side, "-b", "side")
      world.gate("start", "../app.yml", at: side)
      world.write("side/app/a.txt", "changed\n")
      expect(world.gate("check", at: side).exit_code).to eq 0
      expect(world.gate("ok", at: side).exit_code).to eq 0
      world.git(repo, "worktree", "remove", side)
      expect(world.gate("log").stdout).to include(GateWorld::TITLE, "side")
    end
  end
  requirement "gate は、範囲のファイルに秘密情報があると、check を通さず、値は出さずに場所を知らせる" do
    it "止める" do
      world.gate("start", "../app.yml")
      secret = Sandbox::FAKE_TOKEN
      world.write("repo/app/a.txt", "TOKEN = \"#{secret}\"\n")
      world.write("repo/app/new.txt", "TOKEN = \"#{secret}\"\n")
      result = world.gate("check")
      expect(result.exit_code).to eq 1
      expect(result.output).to include("app/a.txt:1", "app/new.txt:1")
      expect(result.output).not_to include(secret)
    end
  end
  requirement "gate は、秘密情報を調べられないと、check を通さず、調べられなかったと知らせる" do
    it "止める" do
      world.without_gitleaks = true
      world.gate("start", "../app.yml")
      world.write("repo/app/a.txt", "TOKEN = \"#{Sandbox::FAKE_TOKEN}\"\n")
      result = world.gate("check")
      expect(result.exit_code).to eq 1
      expect(result.output).to include("gitleaks")
      expect(result.output).not_to include(Sandbox::FAKE_TOKEN)
    end
  end
  requirement "gate は、範囲のファイルにコメントを足すと、check を通さず、足した場所を知らせる" do
    it "止める" do
      world.gate("start", "../app.yml")
      world.write("repo/app/new.rb", "# 足した\nx = 1\n")
      result = world.gate("check")
      expect(result.exit_code).to eq 1
      expect(result.output).to include("app/new.rb:1", "# 足した")
    end
    it "承認済みの指定で通し、記録に残し、変わると止める" do
      world.gate("start", "../app.yml")
      world.write("repo/app/new.rb", "# 足した\nx = 1\n")
      stopped = world.gate("check")
      approved = world.gate("check", "--approve-comments")
      world.write("repo/app/new.rb", "# 足した\n# 増やした\nx = 1\n")
      added = world.gate("check")
      world.write("repo/app/new.rb", "# 別の文\nx = 1\n")
      changed = world.gate("check")
      world.write("repo/app/new.rb", "# 足した\nx = 1\n")
      again = world.gate("check")
      ok = world.gate("ok")
      hash = world.git(repo, "rev-parse", "--short", "HEAD")
      log = world.gate("log", hash)
      expect([stopped.exit_code, approved.exit_code, added.exit_code, changed.exit_code, again.exit_code, ok.exit_code]).to eq [1, 0, 1, 1, 0, 0]
      expect(stopped.output).to include("app/new.rb:1", "# 足した")
      expect(added.output).to include("app/new.rb:2", "# 増やした")
      expect(changed.output).to include("app/new.rb:1", "# 別の文")
      expect(log.stdout).to include("app/new.rb:1", "# 足した")
    end
  end
  requirement "gate は、検査が全部通ると、計画と差分を review に渡して呼ぶ" do
    it "渡して呼ぶ" do
      world.plan("app.yml", purpose: "甲", spec: "乙", design: "丙")
      world.gate("start", "../app.yml")
      world.write("repo/app/a.txt", "changed\n")
      expect(world.gate("check").exit_code).to eq 0
      expect(world.read("ai/first.prompt")).to include("purpose: 甲", "+++ b/app/a.txt", "+changed")
      expect(world.gate("ok").exit_code).to eq 0
      expect(world.git(repo, "log", "-1", "--format=%s")).to eq GateWorld::TITLE
    end
  end
  requirement "gate は、下のフォルダや worktree の下から打っても、先頭と同じに動き、状態と索引を worktree の git フォルダに置く" do
    it "同じに動く" do
      app = File.join(repo, "app")
      world.gate("start", "../app.yml")
      world.write("repo/app/a.txt", "changed\n")
      expect(world.gate("check", at: app).exit_code).to eq 0
      expect(world.gate("ok", at: app).exit_code).to eq 0
      expect(world.git(repo, "log", "-1", "--format=%s")).to eq GateWorld::TITLE
      side = world.path("side")
      world.git(repo, "worktree", "add", "-q", side, "-b", "side")
      expect(world.gate("start", "../../app.yml", at: File.join(side, "app")).exit_code).to eq 0
      expect(File.exist?(File.join(repo, ".git/worktrees/side/gate.json"))).to be true
      expect(Dir[File.join(repo, ".git/gate/plan-reviews/*.json")]).not_to be_empty
      expect(Dir[File.join(repo, ".git/worktrees/side/gate/plan-reviews/*.json")]).to be_empty
      expect(Gate::Context.new(side).index).to eq File.join(repo, ".git/worktrees/side/gate-index")
      world.write("side/app/a.txt", "side changed\n")
      expect(world.gate("check", at: File.join(side, "app")).exit_code).to eq 0
      expect(world.gate("ok", at: File.join(side, "app")).exit_code).to eq 0
      expect(world.git(side, "log", "-1", "--format=%s")).to eq GateWorld::TITLE
      expect(File.exist?(File.join(repo, ".git/gate/log.jsonl"))).to be true
      expect(File.exist?(File.join(repo, ".git/worktrees/side/gate/log.jsonl"))).to be false
    end
  end
  requirement "gate は、check を通っていないか、見せた差分が変わると、ok でコミットしない" do
    it "コミットしない" do
      File.symlink("../doc", File.join(repo, "app/link"))
      world.git(repo, "add", "app/link")
      world.git(repo, "commit", "-q", "-m", "link")
      world.gate("start", "../app.yml")
      world.write("repo/app/a.txt", "changed\n")
      expect(world.gate("ok").exit_code).to eq 1
      expect(world.gate("check").exit_code).to eq 0
      world.write("repo/app/a.txt", "changed again\n")
      expect(world.gate("ok").exit_code).to eq 1
      expect(world.gate("check").exit_code).to eq 0
      File.unlink(File.join(repo, "app/link"))
      File.symlink("../parts", File.join(repo, "app/link"))
      expect(world.gate("ok").exit_code).to eq 1
      expect(world.git(repo, "log", "--format=%s")).to eq "link\nfirst"
    end
    it "check の途中でファイルが変わると、コミットしない" do
      world.gate("start", "../app.yml")
      world.write("repo/app/a.txt", "changed\n")
      world.rewrite_during_claude("app/a.txt", "changed\nlate\n")
      changed = world.gate("check")
      expect(changed.exit_code).to eq 1
      expect(changed.stderr).to include("files changed during check (run gate check again)")
      stopped = world.gate("ok")
      expect(stopped.exit_code).to eq 1
      expect(world.git(repo, "log", "--format=%s")).to eq "first"
    end
    it "check の途中でファイルを書き換えて元に戻しても、コミットしない" do
      world.write("repo/.gate", "app/** printf late >> app/a.txt\n")
      world.gate("start", "../app.yml")
      world.write("repo/app/a.txt", "changed\n")
      world.rewrite_during_claude("app/a.txt", "changed\n")
      changed = world.gate("check")
      expect(changed.exit_code).to eq 1
      expect(changed.stderr).to include("files changed during check (run gate check again)")
      stopped = world.gate("ok")
      expect(stopped.exit_code).to eq 1
      expect(world.git(repo, "log", "--format=%s")).to eq "first"
    end
  end
  requirement "gate は、start の後にコミットが増えるか、持ち込みのファイルに触れると、check も ok も通さない" do
    it "通さない" do
      world.write("repo/doc/readme.txt", "memo\n")
      world.gate("start", "../app.yml")
      world.write("repo/app/a.txt", "changed\n")
      expect(world.gate("check").exit_code).to eq 0
      world.write("repo/parts/clock/clock", "other\n")
      world.git(repo, "commit", "-q", "-m", "intrude", "parts/clock/clock")
      expect([world.gate("check").exit_code, world.gate("ok").exit_code]).to eq [1, 1]
      expect(world.git(repo, "log", "-1", "--format=%s")).to eq "intrude"
      world.gate("abort")
      world.gate("start", "../app.yml")
      expect(world.gate("check").exit_code).to eq 0
      world.write("repo/doc/readme.txt", "more\n")
      expect([world.gate("ok").exit_code, world.gate("check").exit_code]).to eq [1, 1]
      expect(world.git(repo, "log", "-1", "--format=%s")).to eq "intrude"
    end
  end
  requirement "gate は、削除・移動・フォルダからリンクへの置き換えを、見せた差分のままコミットする" do
    it "そのままコミットする" do
      world.gate("start", "../app.yml")
      File.delete(File.join(repo, "app/a.txt"))
      world.git(repo, "rm", "-q", "app/b.txt")
      world.git(repo, "mv", "app/c.txt", "app/d.txt")
      expect(world.gate("check").exit_code).to eq 0
      expect(world.gate("ok").exit_code).to eq 0
      expect(world.git(repo, "show", "--name-status", "--format=").lines(chomp: true).sort).to eq ["D\tapp/a.txt", "D\tapp/b.txt", "R100\tapp/c.txt\tapp/d.txt"]
      expect(world.git(repo, "status", "--short")).to eq ""
      world.gate("start", "../shared.yml")
      FileUtils.mkdir_p(File.join(repo, "shared"))
      world.git(repo, "mv", "doc", "shared/doc")
      File.symlink("shared/doc", File.join(repo, "doc"))
      expect(world.gate("check").exit_code).to eq 0
      expect(world.gate("ok").exit_code).to eq 0
      expect(world.git(repo, "show", "--name-status", "--format=").lines(chomp: true).sort).to eq ["A\tdoc", "R100\tdoc/readme.txt\tshared/doc/readme.txt"]
      expect(world.git(repo, "status", "--short")).to eq ""
    end
  end
  requirement "gate は、abort すると、レビューまで進んだ回だけ記録に残し、作業フォルダの変更は残す" do
    it "記録して変更を残す" do
      world.gate("start", "../app.yml")
      world.write("repo/app/a.txt", "changed\n")
      expect(world.gate("abort").exit_code).to eq 0
      expect(world.gate("log").stdout).not_to include(GateWorld::TITLE)
      world.gate("start", "../app.yml")
      expect(world.gate("check").exit_code).to eq 0
      expect(world.gate("abort").exit_code).to eq 0
      expect(world.gate("log").stdout).to include(GateWorld::TITLE)
      expect(world.git(repo, "status", "--short")).to include("app/a.txt")
    end
  end
  requirement "gate は、merge に -h か --help を渡すと、使い方を出して 0 で終わる" do
    it "使い方を出す" do
      %w[-h --help].each do |flag|
        result = world.gate("merge", flag)
        expect([result.exit_code, result.stdout, result.stderr]).to eq [0, "#{Gate::Merge::USAGE}\n", ""]
      end
      none = world.gate("merge")
      two = world.gate("merge", "a", "b")
      expect([none.exit_code, two.exit_code]).to eq [1, 1]
      expect(none.stderr).to include(Gate::Merge::USAGE)
      expect(two.stderr).to include(Gate::Merge::USAGE)
    end
  end
  requirement "gate は、merge で、gate ok の済んだ枝を @cleanup まで順に通し、main の作業場所の今の枝に取り込む" do
    it "取り込む" do
      world.git(repo, "checkout", "-q", "-b", "trunk")
      prepare_merge
      side = world.path("side")
      world.git(repo, "worktree", "add", "-q", side, "-b", "side")
      world.gate("start", "../app.yml", at: side)
      world.write("side/app/a.txt", "changed\n")
      expect(world.gate("check", at: side).exit_code).to eq 0
      expect(world.gate("ok", at: side).exit_code).to eq 0
      result = world.gate("merge", "side")
      expect(result.exit_code).to eq 0
      hash = world.git(repo, "log", "-1", "--format=%h")
      expect(result.stdout).to include(hash, GateWorld::TITLE)
      expect(world.git(repo, "log", "--format=%s")).to eq "#{GateWorld::TITLE}\ntests\nfirst"
      expect(world.read("ran")).to eq "harness\nscripts\n"
      expect(world.read("wt.ran")).to eq "rm side\n"
      expect(world.git(repo, "rev-parse", "--abbrev-ref", "HEAD")).to eq "trunk"
      expect(world.git(repo, "log", "-1", "--format=%s", "trunk")).to eq GateWorld::TITLE
    end
    it "枝の .gate に @merge の行が無くても、取り込む先の .gate の行を流す" do
      world.git(repo, "checkout", "-q", "-b", "trunk")
      prepare_merge
      side = world.path("side")
      world.git(repo, "worktree", "add", "-q", side, "-b", "side")
      world.write("side/.gate", "")
      world.git(side, "commit", "-q", "-am", "no @merge")
      world.gate("start", "../app.yml", at: side)
      world.write("side/app/a.txt", "changed\n")
      expect(world.gate("check", at: side).exit_code).to eq 0
      expect(world.gate("ok", at: side).exit_code).to eq 0
      result = world.gate("merge", "side")
      expect(result.exit_code).to eq 0
      expect(world.read("ran")).to eq "harness\nscripts\n"
      expect(world.read("wt.ran")).to eq "rm side\n"
      expect(world.git(repo, "log", "-1", "--format=%s")).to eq GateWorld::TITLE
    end
    it "先のコミットが無ければ進まない" do
      world.git(repo, "checkout", "-q", "-b", "trunk")
      prepare_merge
      side = world.path("side")
      world.git(repo, "worktree", "add", "-q", side, "-b", "side")
      result = world.gate("merge", "side")
      expect(result.exit_code).to eq 1
      expect(File.read(merge_log)).to include("no commits ahead of trunk")
      expect(world.git(repo, "log", "--format=%s")).to eq "tests\nfirst"
      expect(Dir.exist?(side)).to be true
    end
  end
  requirement "gate は、merge で @merge の行が無いか途中で失敗すると、理由と出力を残して止まり、取り込んだ後なら main も worktree も残す" do
    it "途中で止まる" do
      prepare_merge
      side = world.path("side")
      world.git(repo, "worktree", "add", "-q", side, "-b", "side")
      world.write("repo/.gate", "")
      empty = world.gate("merge", "side")
      expect([empty.exit_code, File.read(merge_log)]).to eq [1, "no @merge line in .gate, nothing to run"]
      expect(world.git(repo, "log", "--format=%s")).to eq "tests\nfirst"
      expect(world.git(side, "log", "--format=%s")).to eq "tests\nfirst"
      world.git(repo, "checkout", ".gate")
      world.gate("start", "../app.yml", at: side)
      world.write("side/app/a.txt", "changed\n")
      expect(world.gate("check", at: side).exit_code).to eq 0
      still_open = world.gate("merge", "side")
      expect(still_open.exit_code).to eq 1
      expect(File.read(merge_log)).to include("gate ok")
      expect(world.git(side, "log", "--format=%s")).to eq "tests\nfirst"
      expect(world.git(repo, "log", "--format=%s")).to eq "tests\nfirst"
      expect(world.gate("ok", at: side).exit_code).to eq 0
      world.write("fail", "")
      second = world.gate("merge", "side")
      expect(second.exit_code).to eq 1
      expect(File.read(merge_log)).to include("1 spec failed")
      expect(world.git(repo, "log", "--format=%s")).to eq "tests\nfirst"
      File.delete(world.path("fail"))
      world.write("side/memo.txt", "memo\n")
      third = world.gate("merge", "side")
      expect(third.exit_code).to eq 1
      expect(File.read(merge_log)).to include("memo.txt")
      File.delete(world.path("side/memo.txt"))
      world.write("fail-wt", "")
      fourth = world.gate("merge", "side")
      expect(fourth.exit_code).to eq 1
      expect(world.git(repo, "log", "-1", "--format=%s")).to eq GateWorld::TITLE
      expect(Dir.exist?(side)).to be true
    end
  end
end
