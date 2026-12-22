require "json"
require "open3"
require "tmpdir"
require "time"
require "fileutils"
require_relative "../../test/spec_helper"

RSpec.part do
  BIN = File.join(__dir__, "progress")
  LIST = "docs/plans/harness-design/architecture/reorg/replan-2026-12-22.md"
  PLANS = "docs/plans/harness-design/architecture/reorg/2026-12-22"
  IDENTITY = {
    "GIT_AUTHOR_NAME" => "t", "GIT_AUTHOR_EMAIL" => "t@example.com",
    "GIT_COMMITTER_NAME" => "t", "GIT_COMMITTER_EMAIL" => "t@example.com",
  }

  def git(dir, *args)
    out, err, status = Open3.capture3(IDENTITY, "git", *args, chdir: dir)
    raise "git #{args.join(' ')}: #{err}" unless status.success?
    out
  end

  def make_repo(root)
    repo = File.join(root, "repo")
    FileUtils.mkdir_p(repo)
    git(repo, "init", "-q", "-b", "main")
    File.write(File.join(repo, "base.txt"), "base\n")
    git(repo, "add", ".")
    git(repo, "commit", "-q", "-m", "first")
    repo
  end

  def write_list(repo, text)
    file = File.join(repo, LIST)
    FileUtils.mkdir_p(File.dirname(file))
    File.write(file, text)
  end

  def write_plan(repo, name, text)
    file = File.join(repo, PLANS, name)
    FileUtils.mkdir_p(File.dirname(file))
    File.write(file, text)
    file
  end

  def add_worktree(repo, folder, gate)
    path = File.join(File.dirname(repo), folder)
    git(repo, "worktree", "add", "-q", "-b", folder, path)
    git_dir = git(path, "rev-parse", "--absolute-git-dir").strip
    File.write(File.join(git_dir, "gate.json"), JSON.generate(gate))
    path
  end

  def progress_args(list: LIST, plans: PLANS, repo: nil)
    args = [RbConfig.ruby, BIN]
    args += ["--list", list] if list
    args += ["--plans", plans] if plans
    args << repo if repo
    args
  end

  def run_progress(repo, list: LIST, plans: PLANS)
    out, err, status = Open3.capture3(*progress_args(list: list, plans: plans, repo: repo))
    raise "progress failed: #{err}" unless status.success?
    JSON.parse(out)
  end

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
      Dir.mktmpdir do |root|
        repo = make_repo(root)
        write_list(repo, LIST_TEXT)
        plan_file = write_plan(repo, "3-2-sample.yml", PLAN_TEXT)
        add_worktree(repo, "wt-3-2", { "plan" => { "file" => plan_file, "text" => PLAN_TEXT }, "passed" => "abc" })
        data = run_progress(repo)
        expect(data["version"]).to eq 1
        expect(data["stages"]).to eq %w[Building Ready Approved Merged]
        expect(data["attention"]).to eq 2
        group = data["groups"].first
        expect([group["id"], group["title"], group["why"]]).to eq ["3", "見本のまとまり", "見本の理由"]
        by_id = group["items"].to_h { |it| [it["id"], it] }
        expect(by_id["3-1"]["state"]).to eq "done"
        expect(by_id["3-2"].slice("title", "state", "worktree", "stage", "purpose")).to eq(
          "title" => "進んでいる作業", "state" => "doing", "worktree" => "wt-3-2", "stage" => 2,
          "purpose" => "困っていること。終わるとこうなる。"
        )
        expect(Time.iso8601(by_id["3-2"]["at"])).to be_a(Time)
        expect(by_id["3-3"]["state"]).to eq "todo"
        expect(data["others"]).to eq []
      end
    end

    it "LANG の無い環境でも同じ JSON を出す" do
      Dir.mktmpdir do |root|
        repo = make_repo(root)
        write_list(repo, LIST_TEXT)
        plan_file = write_plan(repo, "3-2-sample.yml", PLAN_TEXT)
        add_worktree(repo, "wt-3-2", { "plan" => { "file" => plan_file, "text" => PLAN_TEXT }, "passed" => "abc" })
        unset = %w[LANG LC_ALL LC_CTYPE].to_h { |name| [name, nil] }
        out, err, status = Open3.capture3(unset, *progress_args(repo: repo))
        expect([status.success?, err]).to eq [true, ""]
        with_locale, _err, _status = Open3.capture3({ "LANG" => "ja_JP.UTF-8" }, *progress_args(repo: repo))
        expect(out).to eq with_locale
      end
    end

    it "一覧と計画のフォルダを引数で受け取り、リポジトリからの相対で読む" do
      Dir.mktmpdir do |root|
        repo = make_repo(root)
        list_path = "plans/order.md"
        plans_path = "plans/order"
        FileUtils.mkdir_p(File.join(repo, File.dirname(list_path)))
        File.write(File.join(repo, list_path), LIST_TEXT)
        FileUtils.mkdir_p(File.join(repo, plans_path))
        File.write(File.join(repo, plans_path, "3-2-sample.yml"), PLAN_TEXT)
        add_worktree(repo, "wt-3-2", { "plan" => { "text" => PLAN_TEXT }, "passed" => "abc" })
        data = run_progress(repo, list: list_path, plans: plans_path)
        items = data["groups"].first["items"].to_h { |it| [it["id"], it] }
        expect(items["3-2"].slice("state", "worktree", "stage", "purpose")).to eq(
          "state" => "doing", "worktree" => "wt-3-2", "stage" => 2, "purpose" => "困っていること。終わるとこうなる。"
        )
        expect(items["3-3"]["state"]).to eq "todo"
      end
    end

    it "計画のフォルダが無い時も、一覧だけから作業を出す" do
      Dir.mktmpdir do |root|
        repo = make_repo(root)
        write_list(repo, LIST_TEXT)
        add_worktree(repo, "wt-3-2", { "plan" => { "text" => PLAN_TEXT }, "passed" => "abc" })
        [nil, "no/such/plans"].each do |plans|
          out, err, status = Open3.capture3(*progress_args(plans: plans, repo: repo))
          expect([status.success?, err]).to eq [true, ""]
          items = JSON.parse(out)["groups"].first["items"].to_h { |it| [it["id"], it] }
          expect(items.transform_values { |it| it["state"] }).to eq(
            "3-1" => "done", "3-2" => "todo", "3-3" => "todo"
          )
        end
      end
    end
  end

  FORMAT = File.join(__dir__, "list-format.md")

  requirement "progress は、progress の隣の書き方の md の見本から、まとまりと行を全部出す" do
    it "出す" do
      Dir.mktmpdir do |root|
        repo = make_repo(root)
        FileUtils.mkdir_p(File.join(repo, File.dirname(LIST)))
        FileUtils.cp(FORMAT, File.join(repo, LIST))
        out, err, status = Open3.capture3(*progress_args(repo: repo))
        expect([status.success?, err]).to eq [true, ""]
        expect(JSON.parse(out)["groups"]).to eq [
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
  end

  requirement "progress は、書き方に合わずに読めなかった行を標準エラーに1行ずつ出し、0 で終わる" do
    it "出す" do
      Dir.mktmpdir do |root|
        repo = make_repo(root)
        write_list(repo, [
          "# 見本の計画", "", "## 順番", "", "### 9. 見本のまとまり", "", "なぜ: 見本の理由", "",
          "- [ ] 9-1 読める作業 — 読める説明",
          "### 番号の無い見出し",
          "- 印の無い箇条書き",
          "- [o] 9-2 違う印の作業 — 説明",
          ""
        ].join("\n"))
        out, err, status = Open3.capture3(*progress_args(repo: repo))
        expect(status.success?).to eq true
        expect(err.lines.map(&:chomp)).to eq [
          "progress: skipped #{LIST}:10: unreadable line: ### 番号の無い見出し",
          "progress: skipped #{LIST}:11: unreadable line: - 印の無い箇条書き",
          "progress: skipped #{LIST}:12: unreadable line: - [o] 9-2 違う印の作業 — 説明",
        ]
        items = JSON.parse(out)["groups"].first["items"].to_h { |it| [it["id"], it["state"]] }
        expect(items).to eq("9-1" => "todo")
      end
    end
  end

  requirement "progress は、読めない計画が1つ混ざっても、残りの計画とまとまりを出す" do
    it "出す" do
      Dir.mktmpdir do |root|
        repo = make_repo(root)
        write_list(repo, ["## 順番", "", "### 4. もう一つのまとまり", "", "なぜ: 別の理由", "", "- [ ] 4-1 壊れた側 — 説明", "- [ ] 4-2 読める側 — 説明", ""].join("\n"))
        write_plan(repo, "4-1-broken.yml", "title: [\n")
        write_plan(repo, "4-2-good.yml", PLAN_TEXT)
        add_worktree(repo, "wt-bad", { "plan" => { "text" => "title: [\n" }, "passed" => "x" })
        add_worktree(repo, "wt-good", { "plan" => { "text" => PLAN_TEXT }, "passed" => "x" })
        broken = add_worktree(repo, "wt-broken-gate", {})
        File.write(File.join(git(broken, "rev-parse", "--absolute-git-dir").strip, "gate.json"), "{")
        add_worktree(repo, "wt-empty-gate", {})
        out, err, status = Open3.capture3(*progress_args(repo: repo))
        expect(status.success?).to eq true
        skipped = err.lines.map(&:chomp)
        expect(skipped).to all(match(/\Aprogress: skipped .+: \S/))
        expect(skipped.grep(/4-1-broken\.yml/).first).to end_with("unreadable YAML")
        expect(skipped.grep(/4-1-broken\.yml/).size).to eq 1
        expect(skipped.grep(/wt-broken-gate/).size).to eq 1
        expect(skipped.grep(/wt-broken-gate/).first).to match(/\Aprogress: skipped .+gate\.json: \S/)
        expect(skipped.grep(/wt-empty-gate/).size).to eq 1
        expect(skipped.grep(/wt-empty-gate/).first).to match(/\Aprogress: skipped .+gate\.json: \S/)
        data = JSON.parse(out)
        items = data["groups"].first["items"].to_h { |it| [it["id"], it] }
        expect(items["4-1"]["state"]).to eq "todo"
        expect(items["4-2"].slice("state", "worktree", "stage", "purpose")).to eq(
          "state" => "doing", "worktree" => "wt-good", "stage" => 2, "purpose" => "困っていること。終わるとこうなる。"
        )
        expect(data["others"].map { |it| [it["title"], it["state"], it["worktree"], it["stage"]] }).to eq(
          [["wt-bad", "doing", "wt-bad", 2]]
        )
      end
    end
  end

  requirement "progress は、計画の一覧が読めない時か、まとまりが1つも取れない時に、理由を標準エラーに出して 0 以外で終わる" do
    it "終わる" do
      Dir.mktmpdir do |root|
        repo = make_repo(root)
        _out, err, status = Open3.capture3(*progress_args(repo: repo))
        expect([status.success?, err]).to eq [false, "progress: No such file or directory @ rb_sysopen - #{File.join(repo, LIST)}\n"]
        write_list(repo, "## 順番\n")
        _out, err, status = Open3.capture3(*progress_args(repo: repo))
        expect([status.success?, err]).to eq [false, "progress: no groups in #{LIST}\n"]
      end
    end

    it "--list が無い時は、使い方を標準エラーに出して 0 以外で終わる" do
      [[], ["--plans", PLANS, "/"], ["--list"]].each do |argv|
        out, err, status = Open3.capture3(RbConfig.ruby, BIN, *argv)
        expect([status.success?, out, err.include?("usage: progress --list")]).to eq [false, "", true]
      end
    end
  end

  requirement "progress は、ブランチの段を Building・Ready・Approved・Merged に分け、rebase の途中も Approved にする" do
    it "決める" do
      Dir.mktmpdir do |root|
        repo = make_repo(root)
        write_list(repo, ["## 順番", "", "### 5. 段のまとまり", "", "- [ ] 5-1 作る", "- [ ] 5-2 承認済み", "- [ ] 5-3 rebase 中", "- [ ] 5-4 取り込み済み", ""].join("\n"))
        write_plan(repo, "5-1-a.yml", PLAN_TEXT)
        %w[5-2 5-3 5-4].each { |n| write_plan(repo, "#{n}-a.yml", PLAN_TEXT.sub("見本の計画の題", n)) }
        building = add_worktree(repo, "wt-5-1", { "plan" => { "file" => "5-1-a.yml", "text" => PLAN_TEXT }, "passed" => nil })
        approved = add_worktree(repo, "wt-5-2", {})
        rebasing = add_worktree(repo, "wt-5-3", {})
        merged = add_worktree(repo, "wt-5-4", {})
        File.write(File.join(approved, "x"), "x")
        git(approved, "add", ".")
        git(approved, "commit", "-q", "-m", "x")
        [[approved, "5-2"], [rebasing, "5-3"], [merged, "5-4"]].each do |path, number|
          dir = git(path, "rev-parse", "--absolute-git-dir").strip
          File.delete(File.join(dir, "gate.json"))
          FileUtils.mkdir_p(File.join(dir, "gate"))
          File.write(File.join(dir, "gate", "log.jsonl"), [JSON.generate("outcome" => "ok", "commit" => "0" * 40, "plan" => PLAN_TEXT.sub("見本の計画の題", number)), "{"].join("\n") + "\n")
        end
        FileUtils.mkdir_p(File.join(git(rebasing, "rev-parse", "--absolute-git-dir").strip, "rebase-merge"))
        out, err, status = Open3.capture3(*progress_args(repo: repo))
        expect(status.success?).to eq true
        log_skips = err.lines.map(&:chomp).grep(/gate\/log\.jsonl:2/)
        expect(log_skips.size).to eq 3
        expect(log_skips).to all(match(/\Aprogress: skipped .+: \S/))
        stages = JSON.parse(out)["groups"].first["items"].to_h { |it| [it["id"], it["stage"]] }
        expect(stages).to include("5-1" => 1, "5-2" => 3, "5-3" => 3)
        expect(stages["5-4"]).to eq 4
      end
    end

    it "共通の記録をブランチか worktree で見分ける" do
      Dir.mktmpdir do |root|
        repo = make_repo(root)
        write_list(repo, ["## 順番", "", "### 7. 記録の見分け", "", "- [ ] 7-1 ブランチで見る", "- [ ] 7-2 worktree で見る", "- [ ] 7-3 古い記録", "- [ ] 7-4 別のブランチの記録", ""].join("\n"))
        %w[7-1 7-2 7-3 7-4].each { |n| write_plan(repo, "#{n}-a.yml", PLAN_TEXT.sub("見本の計画の題", n)) }
        by_branch = add_worktree(repo, "wt-7-1", {})
        by_worktree = add_worktree(repo, "wt-7-2", {})
        old = add_worktree(repo, "wt-7-3", {})
        other = add_worktree(repo, "wt-7-4", {})
        [by_branch, by_worktree, old, other].each do |path|
          File.delete(File.join(git(path, "rev-parse", "--absolute-git-dir").strip, "gate.json"))
        end
        common = git(repo, "rev-parse", "--path-format=absolute", "--git-common-dir").strip
        shared = File.join(common, "gate", "log.jsonl")
        FileUtils.mkdir_p(File.dirname(shared))
        record = ->(number, fields) { JSON.generate({ "outcome" => "ok", "commit" => "0" * 40, "plan" => PLAN_TEXT.sub("見本の計画の題", number) }.merge(fields)) }
        File.write(shared, [
          record.call("7-1", "branch" => "wt-7-1", "worktree" => "/elsewhere/wt-7-1"),
          record.call("7-2", "worktree" => by_worktree),
          record.call("7-3", "branch" => "other-branch", "worktree" => "/elsewhere/other"),
          record.call("7-4", "branch" => "another", "worktree" => "/elsewhere/another"),
          record.call("7-4", {}),
        ].join("\n") + "\n")
        old_dir = git(old, "rev-parse", "--absolute-git-dir").strip
        FileUtils.mkdir_p(File.join(old_dir, "gate"))
        File.write(File.join(old_dir, "gate", "log.jsonl"), JSON.generate("outcome" => "ok", "commit" => "0" * 40, "plan" => PLAN_TEXT.sub("見本の計画の題", "7-3")) + "\n")
        stages = run_progress(repo)["groups"].first["items"].to_h { |it| [it["id"], it["stage"]] }
        expect(stages).to eq("7-1" => 4, "7-2" => 4, "7-3" => 4, "7-4" => nil)
      end
    end

    it "作業の worktree に gate.json も記録も .gate も無い時は、作業に段を付けない" do
      Dir.mktmpdir do |root|
        repo = make_repo(root)
        write_list(repo, [
          "## 順番", "", "### 8. 段のまとまり", "",
          "- [ ] 8-1 gate.json だけ", "- [ ] 8-2 記録だけ", "- [ ] 8-3 .gate だけ", "- [ ] 8-4 どれも無い", ""
        ].join("\n"))
        %w[8-1 8-2 8-3 8-4].each { |n| write_plan(repo, "#{n}-a.yml", PLAN_TEXT.sub("見本の計画の題", n)) }
        add_worktree(repo, "wt-8-1", { "plan" => { "file" => "8-1-a.yml", "text" => PLAN_TEXT.sub("見本の計画の題", "8-1") }, "passed" => nil })
        recorded = add_worktree(repo, "wt-8-2", {})
        gated = add_worktree(repo, "wt-8-3", {})
        plain = add_worktree(repo, "wt-8-4", {})
        [recorded, gated, plain].each do |path|
          File.delete(File.join(git(path, "rev-parse", "--absolute-git-dir").strip, "gate.json"))
        end
        File.write(File.join(gated, ".gate"), "# gate\n")
        File.write(File.join(recorded, "y"), "y")
        git(recorded, "add", ".")
        git(recorded, "commit", "-q", "-m", "y")
        dir = git(recorded, "rev-parse", "--absolute-git-dir").strip
        FileUtils.mkdir_p(File.join(dir, "gate"))
        File.write(File.join(dir, "gate", "log.jsonl"), JSON.generate("outcome" => "ok", "commit" => "0" * 40, "plan" => PLAN_TEXT.sub("見本の計画の題", "8-2")) + "\n")
        expect(File.exist?(File.join(repo, ".gate"))).to eq false
        data = run_progress(repo)
        items = data["groups"].first["items"].to_h { |it| [it["id"], it] }
        expect(items["8-1"].slice("state", "stage")).to eq("state" => "doing", "stage" => 1)
        expect(items["8-2"].slice("state", "stage")).to eq("state" => "doing", "stage" => 3)
        %w[8-3 8-4].each do |id|
          expect(items[id]["state"]).to eq "todo"
          expect(items[id]).not_to have_key("stage")
        end
        expect(data["others"]).to eq []
      end
    end
  end

  requirement "progress は、記録の無い先のブランチを段にせず、git が読めない時は 0 以外で終わり、何も書き換えない" do
    it "守る" do
      Dir.mktmpdir do |root|
        repo = make_repo(root)
        write_list(repo, ["## 順番", "", "### 6. あ", "", "- [ ] 6-1 い", ""].join("\n"))
        write_plan(repo, "6-1-a.yml", PLAN_TEXT)
        ahead = add_worktree(repo, "wt-6-1", {})
        File.delete(File.join(git(ahead, "rev-parse", "--absolute-git-dir").strip, "gate.json"))
        File.write(File.join(ahead, "x"), "x")
        git(ahead, "add", ".")
        git(ahead, "commit", "-q", "-m", "x")
        before_ok = Dir.glob("#{root}/**/*", File::FNM_DOTMATCH).reject { it.include?("/.git/") }.map { [it, File.mtime(it)] }
        expect(run_progress(repo)["groups"].first["items"].first["state"]).to eq "todo"
        expect(Dir.glob("#{root}/**/*", File::FNM_DOTMATCH).reject { it.include?("/.git/") }.map { [it, File.mtime(it)] } - before_ok).to be_empty
        plain = File.join(root, "plain")
        FileUtils.mkdir_p(File.join(plain, File.dirname(LIST)))
        FileUtils.cp(File.join(repo, LIST), File.join(plain, LIST))
        before = Dir.glob("#{root}/**/*", File::FNM_DOTMATCH).reject { it.include?("/.git/") }.map { [it, File.mtime(it)] }
        _out, err, status = Open3.capture3(*progress_args(repo: plain))
        expect([status.success?, err]).to eq [false, "progress: git worktree list failed in #{plain}\n"]
        expect(Dir.glob("#{root}/**/*", File::FNM_DOTMATCH).reject { it.include?("/.git/") }.map { [it, File.mtime(it)] } - before).to be_empty
        git(repo, "branch", "-m", "main", "trunk")
        _out, err, status = Open3.capture3(*progress_args(repo: repo))
        expect([status.success?, err]).to eq [false, "progress: no main branch in #{File.realpath(repo)}\n"]
      end
    end
  end

  requirement "progress は、-h と --help で使い方を標準出力に出し、何も読まずに成功で終わる" do
    it "出す" do
      %w[-h --help].each do |option|
        out, _err, status = Open3.capture3(RbConfig.ruby, BIN, option, chdir: "/")
        expect([status.success?, out.start_with?("progress - ")]).to eq [true, true]
      end
    end
  end
end
