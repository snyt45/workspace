require "json"
require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"
require_relative "push_question"
require_relative "../../tools/gate/work"

class CommitWorld < Sandbox
  attr_reader :repo

  def initialize(gated: false, open: false, branch: "main", unsent: 0)
    super()
    @repo = repository("repo", gated)
    repository("other", false)
    git(root, "init", "-q", "--bare", "-b", "main", @origin = path("origin.git"))
    git(@repo, "remote", "add", "origin", @origin)
    git(@repo, "push", "-q", "origin", "main")
    git(@repo, "remote", "set-head", "origin", "main")
    git(@repo, "checkout", "-q", "-b", branch) unless branch == "main"
    unsent.times { |n| git(@repo, "commit", "-q", "--allow-empty", "-m", "未送信#{n}") }
    open_gate if open
  end

  def judge(command, cwd: @repo) = hook_result({ tool_input: { command: }, cwd: })

  def repository(name, gated)
    dir = git_repository(name)
    write("#{name}/a.txt", "a")
    write("#{name}/.gate", "check:\n  - run: harness/test/run\n    when: harness/**\n") if gated
    git(dir, "add", ".")
    git(dir, "commit", "-q", "-m", "first")
    dir
  end

  private

  def hook_result(payload)
    result = run_ruby(File.join(Sandbox::DOTFILES, "harness/guardrails/hook"), "commit", input: payload.to_json)
    answer = result.json&.dig("hookSpecificOutput")
    return [:ask, answer["permissionDecisionReason"].to_s] if result.success? && answer&.dig("permissionDecision") == "ask"
    return [:stop, result.stderr] if result.exit_code == 2
    return [:pass, ""] if result.success? && result.stderr.empty?

    [:broken, result.output]
  end

  def open_gate
    Gate::Work.new(path("repo")).open("plan.yml", Plan.read("title: step\nscope:\n  - a\n"))
  end
end

RSpec.part do
  let(:world) { CommitWorld.new(**world_options) }
  after { world.cleanup }

  def world_options = {}

  # 例: { "git push" => [:ask, ["origin"], 2] } は、確認の文の1行目に origin と件数の 2 がある
  def expect_questions(checks)
    checks.each do |command, (verdict, pieces, count)|
      actual, reason = world.judge(command)
      head = reason.lines.first.to_s
      ok = pieces.all? { head.include?(it) } && (count.nil? || head.match?(/(?<!\d)#{count}(?!\d)/))
      expect([command, actual, ok]).to eq [command, verdict, true]
    end
  end

  requirement "commit は、gate が開いているか .gate があるリポジトリで、書き方が違っても git commit を止める" do
    let(:world_options) { { open: true } }
    it "止める" do
      closed = world.repository("closed", true)
      open_commands = [["git add . && git commit -m x", world.repo], ["git -C repo commit -m x", world.root]]
      variants = [
        "git commit -m x", "GIT_AUTHOR_NAME=x git commit -m x", "git -c user.name=x commit -m x", "git add . ; git commit -m x",
        "(git commit -m x)", "command git commit -m x", "/usr/bin/git commit -m x", "ls # don't\ngit commit -m x",
        "echo $((1 << 2))\ngit commit -m x", "cat <<EOF > memo.md\nnotes\nEOF\ngit commit -m x", "git commit -m 'it",
      ]
      expect(open_commands.map { |command, folder| world.judge(command, cwd: folder).first }).to eq [:stop] * 2
      expect(variants.map { world.judge(it, cwd: closed).first }).to eq [:stop] * variants.size
    end
  end

  requirement "commit は、gate が開いている時、未コミットのまま gate check の結果をリードに報告するよう伝える" do
    let(:world_options) { { open: true } }
    it "ユーザーの ok が要るとは言わない" do
      reason = world.judge("git commit -m x").last
      expect(reason).to include("stop uncommitted and report the gate check result to the lead")
      expect(reason).not_to include("user")
    end
  end

  requirement "commit は、引用符や heredoc 本文と、commit・push でない命令と、.gate も gate も無い所の git commit を止めない" do
    let(:world_options) { { gated: true, open: true } }
    it "止めない" do
      commands = [
        %q(echo "run git commit after ok"),
        "cat <<'EOF' > memo.md\nnext: git commit -m x\ngit commit -m y\nEOF",
        "git merge main",
      ]
      outside = ["cd other && git commit -m x"]
      expect(commands.map { world.judge(it).first }).to eq [:pass] * commands.size
      expect(outside.map { world.judge(it, cwd: world.root).first }).to eq [:pass]
      expect(world.judge("git commit -m x", cwd: world.path("other")).first).to eq :pass
    end
  end

  requirement "commit は、main へ届く push だけに、送る先と件数を添えて確認を出す" do
    let(:world_options) { { gated: true, unsent: 2 } }
    it "確認を出す" do
      remote = world.git(world.repo, "remote")
      branch = world.git(world.repo, "branch", "--show-current")
      expect_questions({
        "git push" => [:ask, [remote, branch], 2], "git push origin main" => [:ask, [remote, branch], 2],
        "git push --all" => [:ask, [Push::ALL_BRANCHES, remote, branch], 2],
        "git push --tags" => [:pass, [], nil], "gh stack push" => [:pass, [], nil],
      })
      world.git(world.repo, "checkout", "-q", "-b", "feature")
      world.git(world.repo, "commit", "-q", "--allow-empty", "-m", "未送信2")
      expect_questions({
        "git push --delete origin main" => [:ask, ["delete", remote, "main"], 0],
        "git push origin refs/heads/*:refs/heads/*" => [:ask, ["refs/heads/*", remote, "main"], nil],
        "git push origin refs/heads/*:refs/heads/main" => [:ask, ["refs/heads/*", remote, "main"], nil],
        "git push origin feature:main" => [:ask, ["feature", remote, "main"], 3],
        "git push -u origin feature" => [:pass, [], nil],
      })
    end
  end

  requirement "main へ届く push を打つと、commit は、件数の行の下に、送るコミットのハッシュと題を新しい順に並べる" do
    let(:world_options) { { unsent: 2 } }
    it "並べる" do
      newest, older = world.git(world.repo, "log", "-2", "--format=%h").split

      expect(world.judge("git push").last.lines(chomp: true).drop(1)).to eq ["- #{newest} 未送信1", "- #{older} 未送信0"]
    end
  end

  requirement "送るコミットが10件を超える場合、commit は、新しい10件を並べ、残りの件数を最後の行に出す" do
    let(:world_options) { { unsent: 10 } }
    it "10件は全部、12件は10件と残り2件を出す" do
      ten = world.judge("git push").last.lines(chomp: true)
      2.times { |n| world.git(world.repo, "commit", "-q", "--allow-empty", "-m", "追加#{n}") }
      twelve = world.judge("git push").last.lines(chomp: true)

      expect([ten.size, ten.last]).to match [11, end_with("未送信0")]
      expect([twelve.size, twelve[1], twelve[10], twelve.last]).to match [12, end_with("追加1"), end_with("未送信2"), "and 2 more"]
    end
  end

  requirement "main を消す push か、送るコミットを調べられない push を打つと、commit は、件数の1行だけを出す" do
    let(:world_options) { { unsent: 2 } }
    it "1行だけ出す" do
      deleted = world.judge("git push --delete origin main").last
      unknown = world.judge("git push fork main").last

      expect([deleted.lines.size, deleted]).to match [1, end_with("push to main (delete → origin/main, 0 commit(s))")]
      expect([unknown.lines.size, unknown]).to match [1, end_with("push to main (main → fork/main, unknown commit(s))")]
    end
  end

  requirement "main とほかのブランチがある時に git push --branches を打つと、commit は、--all と同じ確認を出す" do
    let(:world_options) { { unsent: 2 } }
    it "確認を出す" do
      world.git(world.repo, "checkout", "-q", "-b", "feature")
      answer = world.judge("git push --branches origin")
      expect(answer).to eq world.judge("git push --all origin")
      expect(answer.first).to eq :ask
    end
  end

  requirement "リモートにも main がある時に「git push origin :」を打つと、commit は、main への push の確認を出す" do
    let(:world_options) { { unsent: 2 } }
    it "確認を出す" do
      ["git push origin :", "git push origin +:"].each do |command|
        verdict, reason = world.judge(command)
        expect([command, verdict]).to eq [command, :ask]
        expect(reason).to include("push to main (refs/heads/main → origin/main, 2 commit(s))")
      end
    end
  end

  requirement "リモートに main が無い時に「git push origin :」を打つと、commit は、main への push の確認を出さない" do
    let(:world_options) { { branch: "feature", unsent: 1 } }
    it "通す" do
      world.git(world.repo, "push", "-q", "origin", "feature")
      world.git(world.repo, "update-ref", "-d", "refs/remotes/origin/main")
      expect(world.judge("git push origin :")).to eq [:pass, ""]
    end
  end

  requirement "main にいて「git push origin @」を打つと、commit は、main への push の確認を出す" do
    let(:world_options) { { unsent: 2 } }
    it "確認を出す" do
      expect_questions({ "git push origin @" => [:ask, ["push to main (main → origin/main, 2 commit(s))"], nil] })
    end
  end

  requirement "送り先を heads/main と書いた push を打つと、commit は、main への push の確認を出す" do
    let(:world_options) { { branch: "feature", unsent: 1 } }
    it "確認を出す" do
      expect_questions({
        "git push origin feature:heads/main" => [:ask, ["push to main (feature → origin/main, 1 commit(s))"], nil],
        "git push --delete origin heads/main" => [:ask, ["push to main (delete → origin/main, 0 commit(s))"], nil],
      })
    end
  end

  requirement "「--al」「--branc」「--mirr」のように省略して全ブランチを送ると、commit は、main への push の確認を出す" do
    let(:world_options) { { branch: "feature", unsent: 2 } }
    it "確認を出す" do
      asked = [:ask, ["push to main (all branches → origin/main, 2 commit(s))"], nil]
      expect_questions(%w[--al --branc --mirr].to_h { ["git push #{it} origin", asked] })
    end
  end

  requirement "push.default が matching でリモートにも main があると、commit は、引数の無い push に確認を出す" do
    let(:world_options) { { unsent: 2 } }
    it "確認を出す" do
      world.git(world.repo, "checkout", "-q", "-b", "feature")
      world.git(world.repo, "config", "push.default", "matching")
      asked = [:ask, ["push to main (refs/heads/main → origin/main, 2 commit(s))"], nil]
      expect_questions({ "git push" => asked, "git push origin" => asked })
    end
  end

  requirement "push.default が upstream で上流が main だと、commit は、引数の無い push に確認を出す" do
    let(:world_options) { { branch: "topic", unsent: 1 } }
    it "確認を出す" do
      world.git(world.repo, "branch", "-q", "--set-upstream-to", "origin/main")
      %w[upstream tracking].each do |value|
        world.git(world.repo, "config", "push.default", value)
        expect_questions({ "git push" => [:ask, ["push to main (topic → origin/main, 1 commit(s))"], nil], "git push --tag" => [:pass, [], nil] })
      end
    end
  end

  requirement "リモートの名前を打たない push では、commit は、--repo か git の設定で決まる実際の送り先の名前を確認に出す" do
    it "送り先を出す" do
      expect(world.judge("git push --repo=fork").last).to include("→ fork/main")
      %w[branch.main.remote remote.pushDefault branch.main.pushRemote].zip(%w[up shared fork]).each do |key, name|
        world.git(world.repo, "config", key, name)
        expect([key, world.judge("git push").last]).to match [key, include("→ #{name}/main")]
      end
    end

    it "送り先に HEAD が無くても、origin の既定ブランチと main への push は確認を出す" do
      world.git(world.repo, "push", "-q", "origin", "main:master")
      world.git(world.repo, "remote", "set-head", "origin", "master")
      world.git(world.repo, "config", "remote.pushDefault", "fork")
      expect(world.judge("git push fork main").last).to include("→ fork/main")
      world.git(world.repo, "checkout", "-q", "-b", "master")
      expect(world.judge("git push").last).to include("push to master (master → fork/master")
    end
  end

  requirement "commit は、リポジトリの外のフォルダで git push を打つと、確認を出さずに通す" do
    it "通す" do
      ground = world.folder("plain")
      expect(world.judge("git push", cwd: ground)).to eq [:pass, ""]
    end
  end

  requirement "commit は、上流の無いブランチの push でも、main へ届くなら確認を出し、届かないなら通す" do
    let(:world_options) { { branch: "topic", unsent: 1 } }
    it "分ける" do
      expect(world.judge("git push")).to eq [:pass, ""]
      result = world.judge("git push origin topic:main")
      expect(result.first).to eq :ask
      expect(result.last).to include("push to main (topic → origin/main, 1 commit(s))")
    end
  end
end
