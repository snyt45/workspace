require "json"
require "time"
require_relative "../../test/sandbox"
require_relative "../../test/spec_helper"

RSpec.part do
  BIN = File.join(__dir__, "progress")
  LIST = "docs/plans/harness-design/architecture/reorg/replan-2026-12-22.md"
  PLANS = "docs/plans/harness-design/architecture/reorg/2026-12-22"

  let(:sandbox) { Sandbox.new }
  let(:repo) do
    dir = sandbox.git_repository("repo")
    sandbox.write("repo/base.txt", "base\n")
    commit(dir, "first")
    dir
  end
  after { sandbox.cleanup }

  def commit(dir, message)
    sandbox.git(dir, "add", ".")
    sandbox.git(dir, "commit", "-q", "-m", message)
  end

  def commit_file(dir, name)
    File.write(File.join(dir, name), name)
    commit(dir, name)
  end

  def git_dir(dir) = sandbox.git(dir, "rev-parse", "--absolute-git-dir")

  def write_list(repo, text, path: LIST) = sandbox.write(File.join(File.basename(repo), path), text)

  def write_plan(repo, name, text, folder: PLANS) = sandbox.write(File.join(File.basename(repo), folder, name), text)

  def add_worktree(repo, folder, gate)
    path = sandbox.path(folder)
    sandbox.git(repo, "worktree", "add", "-q", "-b", folder, path)
    File.write(File.join(git_dir(path), "gate.json"), JSON.generate(gate))
    path
  end

  def delete_gate(*dirs) = dirs.each { File.delete(File.join(git_dir(it), "gate.json")) }

  def record(number, fields = {})
    JSON.generate({ "outcome" => "ok", "commit" => "0" * 40, "plan" => PLAN_TEXT.sub("見本の計画の題", number) }.merge(fields))
  end

  def write_log(dir, *lines)
    FileUtils.mkdir_p(File.join(dir, "gate"))
    File.write(File.join(dir, "gate", "log.jsonl"), lines.join("\n") + "\n")
  end

  def snapshot
    Dir.glob("#{sandbox.root}/**/*", File::FNM_DOTMATCH).reject { it.include?("/.git/") }.map { [it, File.mtime(it)] }
  end

  def progress(repo, list: LIST, plans: PLANS, env: {})
    args = ["--list", list]
    args += ["--plans", plans] if plans
    sandbox.run_ruby(BIN, *args, repo, env: env)
  end

  def run_progress(repo)
    result = progress(repo)
    raise "progress failed: #{result.stderr}" unless result.success?
    result.json
  end

  def items_by_id(data) = data["groups"].first["items"].to_h { |it| [it["id"], it] }

  LIST_TEXT = [
    "# 見本の計画", "", "## 順番", "", "### 3. 見本のまとまり", "", "なぜ: 見本の理由", "",
    "- [x] 3-1 済みの作業 — 済みの説明", "- [ ] 3-2 進んでいる作業 — 進んでいる説明", "- [ ] 3-3 まだの作業 — まだの説明", "", "## 次", ""
  ].join("\n")

  PLAN_TEXT = <<~YAML
    title: 見本の計画の題
    purpose: 困っていること。終わるとこうなる。
    scope:
      - app/**
    spec:
      - 見本の仕様
    design:
      - 見本の設計
  YAML

  requirement "progress は、計画のまとまりと gate の段を、決めた形の JSON に直す" do
    it "直す" do
      write_list(repo, LIST_TEXT)
      plan_file = write_plan(repo, "3-2-sample.yml", PLAN_TEXT)
      add_worktree(repo, "wt-3-2", { "plan" => { "file" => plan_file, "text" => PLAN_TEXT }, "passed" => "abc" })
      data = run_progress(repo)
      expect(data["version"]).to eq 1
      expect(data["stages"]).to eq %w[Building Ready Approved Merged]
      expect(data["attention"]).to eq 2
      group = data["groups"].first
      expect([group["id"], group["title"], group["why"]]).to eq ["3", "見本のまとまり", "見本の理由"]
      by_id = items_by_id(data)
      expect(by_id["3-1"]["state"]).to eq "done"
      expect(by_id["3-2"].slice("title", "state", "worktree", "stage", "purpose")).to eq(
        "title" => "進んでいる作業", "state" => "doing", "worktree" => "wt-3-2", "stage" => 2,
        "purpose" => "困っていること。終わるとこうなる。"
      )
      expect(Time.iso8601(by_id["3-2"]["at"])).to be_a(Time)
      expect(by_id["3-3"]["state"]).to eq "todo"
      expect(data["others"]).to eq []
    end

    it "LANG の無い環境でも同じ JSON を出す" do
      write_list(repo, LIST_TEXT)
      plan_file = write_plan(repo, "3-2-sample.yml", PLAN_TEXT)
      add_worktree(repo, "wt-3-2", { "plan" => { "file" => plan_file, "text" => PLAN_TEXT }, "passed" => "abc" })
      result = progress(repo, env: Sandbox::NO_LOCALE)
      expect([result.success?, result.stderr]).to eq [true, ""]
      expect(result.stdout).to eq progress(repo, env: { "LANG" => "ja_JP.UTF-8" }).stdout
    end

    it "計画のフォルダが無い時も、一覧だけから作業を出す" do
      write_list(repo, LIST_TEXT)
      add_worktree(repo, "wt-3-2", { "plan" => { "text" => PLAN_TEXT }, "passed" => "abc" })
      [nil, "no/such/plans"].each do |plans|
        result = progress(repo, plans: plans)
        expect([result.success?, result.stderr]).to eq [true, ""]
        items = items_by_id(result.json)
        expect(items.transform_values { |it| it["state"] }).to eq(
          "3-1" => "done", "3-2" => "todo", "3-3" => "todo"
        )
      end
    end
  end

  FORMAT = File.join(__dir__, "list-format.md")

  requirement "progress は、progress の隣の書き方の md の見本から、まとまりと行を全部出す" do
    it "出す" do
      write_list(repo, File.read(FORMAT))
      result = progress(repo)
      expect([result.success?, result.stderr]).to eq [true, ""]
      expect(result.json["groups"]).to eq [
        {
          "id" => "3", "title" => "まとまりの見出し", "why" => "まとまりをする理由の1行",
          "items" => [
            { "id" => "3-1", "title" => "済んだ作業の題", "state" => "done" },
            { "id" => "3-2", "title" => "進んでいる作業の題", "state" => "todo" },
            { "id" => "3-3", "title" => "まだの作業の題", "state" => "todo" },
          ],
        },
      ]
    end
  end

  requirement "progress は、書き方に合わずに読めなかった行を標準エラーに1行ずつ出し、0 で終わる" do
    it "出す" do
      write_list(repo, [
        "# 見本の計画", "", "## 順番", "", "### 9. 見本のまとまり", "", "なぜ: 見本の理由", "",
        "- [ ] 9-1 読める作業 — 読める説明",
        "### 番号の無い見出し",
        "- 印の無い箇条書き",
        "- [o] 9-2 違う印の作業 — 説明",
        ""
      ].join("\n"))
      result = progress(repo)
      expect(result.success?).to eq true
      expect(result.stderr.lines.map(&:chomp)).to eq [
        "progress: skipped #{LIST}:10: unreadable line: ### 番号の無い見出し",
        "progress: skipped #{LIST}:11: unreadable line: - 印の無い箇条書き",
        "progress: skipped #{LIST}:12: unreadable line: - [o] 9-2 違う印の作業 — 説明",
      ]
      items = items_by_id(result.json).transform_values { |it| it["state"] }
      expect(items).to eq("9-1" => "todo")
    end
  end

  requirement "progress は、読めない計画が1つ混ざっても、残りの計画とまとまりを出す" do
    it "既定と違う一覧と計画のフォルダを --list と --plans で渡しても読み、読めない物だけ飛ばす" do
      write_list(repo, ["## 順番", "", "### 4. もう一つのまとまり", "", "なぜ: 別の理由", "", "- [ ] 4-1 壊れた側 — 説明", "- [ ] 4-2 読める側 — 説明", ""].join("\n"), path: "plans/order.md")
      write_plan(repo, "4-1-broken.yml", "title: [\n", folder: "plans/order")
      write_plan(repo, "4-2-good.yml", PLAN_TEXT, folder: "plans/order")
      add_worktree(repo, "wt-bad", { "plan" => { "text" => "title: [\n" }, "passed" => "x" })
      add_worktree(repo, "wt-good", { "plan" => { "text" => PLAN_TEXT }, "passed" => "x" })
      broken = add_worktree(repo, "wt-broken-gate", {})
      File.write(File.join(git_dir(broken), "gate.json"), "{")
      add_worktree(repo, "wt-empty-gate", {})
      result = progress(repo, list: "plans/order.md", plans: "plans/order")
      expect(result.success?).to eq true
      skipped = result.stderr.lines.map(&:chomp)
      expect(skipped).to all(match(/\Aprogress: skipped .+: \S/))
      expect(skipped.grep(/4-1-broken\.yml/).first).to end_with("unreadable YAML")
      expect(skipped.grep(/4-1-broken\.yml/).size).to eq 1
      expect(skipped.grep(/wt-broken-gate/).size).to eq 1
      expect(skipped.grep(/wt-broken-gate/).first).to match(/\Aprogress: skipped .+gate\.json: \S/)
      expect(skipped.grep(/wt-empty-gate/).size).to eq 1
      expect(skipped.grep(/wt-empty-gate/).first).to match(/\Aprogress: skipped .+gate\.json: \S/)
      data = result.json
      items = items_by_id(data)
      expect(items["4-1"]["state"]).to eq "todo"
      expect(items["4-2"].slice("state", "worktree", "stage", "purpose")).to eq(
        "state" => "doing", "worktree" => "wt-good", "stage" => 2, "purpose" => "困っていること。終わるとこうなる。"
      )
      expect(data["others"].map { |it| [it["title"], it["state"], it["worktree"], it["stage"]] }).to eq(
        [["wt-bad", "doing", "wt-bad", 2]]
      )
    end
  end

  requirement "progress は、計画の一覧が読めない時か、まとまりが1つも取れない時に、理由を標準エラーに出して 0 以外で終わる" do
    it "終わる" do
      result = progress(repo)
      expect([result.success?, result.stderr]).to eq [false, "progress: No such file or directory @ rb_sysopen - #{File.join(repo, LIST)}\n"]
      write_list(repo, "## 順番\n")
      result = progress(repo)
      expect([result.success?, result.stderr]).to eq [false, "progress: no groups in #{LIST}\n"]
    end

    it "--list が無い時は、使い方を標準エラーに出して 0 以外で終わる" do
      [[], ["--plans", PLANS, "/"], ["--list"]].each do |argv|
        result = sandbox.run_ruby(BIN, *argv)
        expect([result.success?, result.stdout, result.stderr.include?("usage: progress --list")]).to eq [false, "", true]
      end
    end
  end

  requirement "progress は、ブランチの段を Building・Ready・Approved・Merged に分け、rebase の途中も Approved にする" do
    it "決める" do
      write_list(repo, ["## 順番", "", "### 5. 段のまとまり", "", "- [ ] 5-1 作る", "- [ ] 5-2 承認済み", "- [ ] 5-3 rebase 中", "- [ ] 5-4 取り込み済み", ""].join("\n"))
      write_plan(repo, "5-1-a.yml", PLAN_TEXT)
      %w[5-2 5-3 5-4].each { |n| write_plan(repo, "#{n}-a.yml", PLAN_TEXT.sub("見本の計画の題", n)) }
      building = add_worktree(repo, "wt-5-1", { "plan" => { "file" => "5-1-a.yml", "text" => PLAN_TEXT }, "passed" => nil })
      approved = add_worktree(repo, "wt-5-2", {})
      rebasing = add_worktree(repo, "wt-5-3", {})
      merged = add_worktree(repo, "wt-5-4", {})
      commit_file(approved, "x")
      delete_gate(approved, rebasing, merged)
      common = sandbox.git(repo, "rev-parse", "--path-format=absolute", "--git-common-dir")
      write_log(common,
        record("5-2", "worktree" => approved),
        record("5-3", "worktree" => rebasing),
        record("5-4", "worktree" => merged))
      FileUtils.mkdir_p(File.join(git_dir(rebasing), "rebase-merge"))
      stages = items_by_id(run_progress(repo)).transform_values { |it| it["stage"] }
      expect(stages).to include("5-1" => 1, "5-2" => 3, "5-3" => 3)
      expect(stages["5-4"]).to eq 4
    end

    it "共通の記録をブランチか worktree で見分ける" do
      write_list(repo, ["## 順番", "", "### 7. 記録の見分け", "", "- [ ] 7-1 ブランチで見る", "- [ ] 7-2 worktree で見る", "- [ ] 7-3 古い記録", "- [ ] 7-4 別のブランチの記録", ""].join("\n"))
      %w[7-1 7-2 7-3 7-4].each { |n| write_plan(repo, "#{n}-a.yml", PLAN_TEXT.sub("見本の計画の題", n)) }
      by_branch = add_worktree(repo, "wt-7-1", {})
      by_worktree = add_worktree(repo, "wt-7-2", {})
      old = add_worktree(repo, "wt-7-3", {})
      other = add_worktree(repo, "wt-7-4", {})
      delete_gate(by_branch, by_worktree, old, other)
      common = sandbox.git(repo, "rev-parse", "--path-format=absolute", "--git-common-dir")
      write_log(common,
        record("7-1", "branch" => "wt-7-1", "worktree" => "/elsewhere/wt-7-1"),
        record("7-2", "worktree" => by_worktree),
        record("7-3", "branch" => "other-branch", "worktree" => "/elsewhere/other"),
        record("7-4", "branch" => "another", "worktree" => "/elsewhere/another"),
        record("7-4"))
      write_log(git_dir(old), record("7-3"))
      stages = items_by_id(run_progress(repo)).transform_values { |it| it["stage"] }
      expect(stages).to eq("7-1" => 4, "7-2" => 4, "7-3" => nil, "7-4" => nil)
    end

    it "作業の worktree に gate.json も記録も .gate も無い時は、作業に段を付けない" do
      write_list(repo, [
        "## 順番", "", "### 8. 段のまとまり", "",
        "- [ ] 8-1 gate.json だけ", "- [ ] 8-2 記録だけ", "- [ ] 8-3 .gate だけ", "- [ ] 8-4 どれも無い", ""
      ].join("\n"))
      %w[8-1 8-2 8-3 8-4].each { |n| write_plan(repo, "#{n}-a.yml", PLAN_TEXT.sub("見本の計画の題", n)) }
      add_worktree(repo, "wt-8-1", { "plan" => { "file" => "8-1-a.yml", "text" => PLAN_TEXT.sub("見本の計画の題", "8-1") }, "passed" => nil })
      recorded = add_worktree(repo, "wt-8-2", {})
      gated = add_worktree(repo, "wt-8-3", {})
      plain = add_worktree(repo, "wt-8-4", {})
      delete_gate(recorded, gated, plain)
      File.write(File.join(gated, ".gate"), "# gate\n")
      commit_file(recorded, "y")
      common = sandbox.git(repo, "rev-parse", "--path-format=absolute", "--git-common-dir")
      write_log(common, record("8-2", "worktree" => recorded))
      expect(File.exist?(File.join(repo, ".gate"))).to eq false
      data = run_progress(repo)
      items = items_by_id(data)
      expect(items["8-1"].slice("state", "stage")).to eq("state" => "doing", "stage" => 1)
      expect(items["8-2"].slice("state", "stage")).to eq("state" => "doing", "stage" => 3)
      %w[8-3 8-4].each do |id|
        expect(items[id]["state"]).to eq "todo"
        expect(items[id]).not_to have_key("stage")
      end
      expect(data["others"]).to eq []
    end
  end

  requirement "progress は、共通の記録に壊れた行がある時は、壊れた行を飛ばして残りを出す" do
    it "飛ばして残りを出す" do
      write_list(repo, ["## 順番", "", "### 9. 記録の壊れ", "", "- [ ] 9-1 読める記録", ""].join("\n"))
      write_plan(repo, "9-1-a.yml", PLAN_TEXT.sub("見本の計画の題", "9-1"))
      work = add_worktree(repo, "wt-9-1", {})
      delete_gate(work)
      commit_file(work, "x")
      common = sandbox.git(repo, "rev-parse", "--path-format=absolute", "--git-common-dir")
      write_log(common, record("9-1", "worktree" => work), "{")
      result = progress(repo)
      expect(result.success?).to eq true
      skipped = result.stderr.lines.map(&:chomp)
      expect(skipped.size).to eq 1
      expect(skipped.first).to match(/\Aprogress: skipped #{Regexp.escape(File.join(common, "gate", "log.jsonl"))}:2: \S/)
      expect(items_by_id(result.json)["9-1"]["stage"]).to eq 3
    end
  end

  requirement "progress は、記録の無い先のブランチを段にせず、git が読めない時は 0 以外で終わり、何も書き換えない" do
    it "守る" do
      write_list(repo, ["## 順番", "", "### 6. あ", "", "- [ ] 6-1 い", ""].join("\n"))
      write_plan(repo, "6-1-a.yml", PLAN_TEXT)
      ahead = add_worktree(repo, "wt-6-1", {})
      delete_gate(ahead)
      commit_file(ahead, "x")
      before_ok = snapshot
      expect(run_progress(repo)["groups"].first["items"].first["state"]).to eq "todo"
      expect(snapshot - before_ok).to be_empty
      plain = sandbox.folder("plain")
      write_list(plain, File.read(File.join(repo, LIST)))
      before = snapshot
      result = progress(plain)
      expect([result.success?, result.stderr]).to eq [false, "progress: git worktree list failed in #{plain}\n"]
      expect(snapshot - before).to be_empty
      sandbox.git(repo, "branch", "-m", "main", "trunk")
      result = progress(repo)
      expect([result.success?, result.stderr]).to eq [false, "progress: no main branch in #{repo}\n"]
    end
  end

  requirement "progress は、-h と --help で使い方を標準出力に出し、何も読まずに成功で終わる" do
    it "出す" do
      %w[-h --help].each do |option|
        result = sandbox.run([RbConfig.ruby, BIN, option], chdir: "/")
        expect([result.success?, result.stdout.start_with?("progress - ")]).to eq [true, true]
      end
    end
  end
end
