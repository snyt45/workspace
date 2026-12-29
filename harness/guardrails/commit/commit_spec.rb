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
end
