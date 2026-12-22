require "json"
require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"
require_relative "push"
require_relative "../../tools/gate/state"

class CommitWorld < Sandbox
  attr_reader :repo, :worktree

  def initialize(gated: false, open: false, worktree: false, branch: "main", unsent: 0, parts: nil)
    super()
    @repo = repository("repo", gated)
    repository("other", false)
    if parts
      write("repo/harness/parts.yml", "key0: 0\n")
      git(@repo, "add", "harness/parts.yml")
      git(@repo, "commit", "-q", "-m", "parts base")
    end
    git(root, "init", "-q", "--bare", "-b", "main", @origin = path("origin.git"))
    git(@repo, "remote", "add", "origin", @origin)
    git(@repo, "push", "-q", "origin", "main")
    git(@repo, "remote", "set-head", "origin", "main")
    git(@repo, "checkout", "-q", "-b", branch) unless branch == "main"
    unsent.times { |n| git(@repo, "commit", "-q", "--allow-empty", "-m", "未送信#{n}") }
    write_parts(parts) if parts
    @worktree = path("worktree").tap { git(@repo, "worktree", "add", "-q", it, "-b", "side") } if worktree
    open_gate if open
  end

  def judge(command, cwd: @repo) = hook_result({ tool_input: { command: }, cwd: })

  def judge_write(tool, file, cwd = root)
    key = tool == "NotebookEdit" ? :notebook_path : :file_path
    hook_result({ tool_name: tool, tool_input: { key => path(file) }, cwd: })
  end

  def link_to_dot_git = FileUtils.ln_s(path("repo/.git"), path("shortcut"))

  private

  def hook_result(payload)
    result = run_ruby(File.join(Sandbox::DOTFILES, "harness/guardrails/hook"), "commit", input: payload.to_json)
    answer = result.json&.dig("hookSpecificOutput")
    return [:ask, answer["permissionDecisionReason"].to_s] if result.success? && answer&.dig("permissionDecision") == "ask"
    return [:stop, result.stderr] if result.exit_code == 2
    return [:pass, ""] if result.success? && result.stderr.empty?

    [:broken, result.output]
  end

  def repository(name, gated)
    dir = git_repository(name)
    write("#{name}/a.txt", "a")
    write("#{name}/.gate", "harness/** harness/doctor\n") if gated
    git(dir, "add", ".")
    git(dir, "commit", "-q", "-m", "first")
    dir
  end

  def write_parts(count)
    write("repo/harness/parts.yml", (1..count).map { "key#{it}: #{it}\n" }.join)
    git(@repo, "add", "harness/parts.yml")
    git(@repo, "commit", "-q", "-m", "parts.yml")
  end

  def open_gate
    Gate::State.new(path("repo/.git/gate.json")).create(plan: { "text" => "title: step\n" }, base: "", carried: [])
  end
end

RSpec.part do
  let(:world) { CommitWorld.new(**world_options) }
  after { world.cleanup }

  def world_options = {}

  requirement "commit は、gate が開いているか .gate があるリポジトリで、書き方が違っても git commit を止める" do
    let(:world_options) { { open: true } }
    it "止める" do
      world # 先に作る（HOME の保存と復元の順を、後始末と逆にしない）
      closed = CommitWorld.new(gated: true)
      open_commands = [["git add . && git commit -m x", world.repo], ["git -C repo commit -m x", world.root]]
      variants = [
        "git commit -m x", "GIT_AUTHOR_NAME=x git commit -m x", "git -c user.name=x commit -m x", "git add . ; git commit -m x",
        "(git commit -m x)", "command git commit -m x", "/usr/bin/git commit -m x", "ls # don't\ngit commit -m x",
        "echo $((1 << 2))\ngit commit -m x", "cat <<EOF > memo.md\nnotes\nEOF\ngit commit -m x", "git commit -m 'it",
      ]
      expect(open_commands.map { |command, folder| world.judge(command, cwd: folder).first }).to eq [:stop] * 2
      expect(variants.map { closed.judge(it).first }).to eq [:stop] * variants.size
    ensure
      closed&.cleanup
    end
  end

  requirement "commit は、引用符や heredoc 本文と、commit・push でない命令と、.gate も gate も無い所の git commit を止めない" do
    let(:world_options) { { gated: true, open: true } }
    it "止めない" do
      world # 先に作る（HOME の保存と復元の順を、後始末と逆にしない）
      closed = CommitWorld.new
      commands = [
        %q(echo "run git commit after ok"),
        "cat <<'EOF' > memo.md\nnext: git commit -m x\ngit commit -m y\nEOF",
        "git merge main",
      ]
      outside = ["cd other && git commit -m x"]
      expect(commands.map { world.judge(it).first }).to eq [:pass] * commands.size
      expect(outside.map { world.judge(it, cwd: world.root).first }).to eq [:pass]
      expect(closed.judge("git commit -m x").first).to eq :pass
    ensure
      closed&.cleanup
    end
  end

  requirement "commit は、.gate があるリポジトリの .git への書き込みを Edit・Write・NotebookEdit・worktree・リンク先でも止める" do
    let(:world_options) { { gated: true, open: true, worktree: true } }
    it "止める" do
      world.link_to_dot_git
      writes = [
        ["Edit", "repo/.git/gate.json", world.root], ["Write", "repo/.git/hooks/pre-commit", world.root],
        ["NotebookEdit", "repo/.git/note.ipynb", world.root], ["Write", "repo/.git/worktrees/worktree/gate.json", world.worktree],
        ["Write", "shortcut/newdir/new.txt", world.root],
      ]
      expect(writes.map { world.judge_write(*it).first }).to eq [:stop] * writes.size
    end
  end

  requirement "commit は、.git の外と .gate が無いリポジトリの .git への書き込みを止めない" do
    let(:world_options) { { gated: true } }
    it "止めない" do
      writes = [["Edit", "repo/a.txt"], ["Write", "other/.git/config"]]
      expect(writes.map { world.judge_write(*it).first }).to eq [:pass] * writes.size
    end
  end

  requirement "commit は、main へ届く push だけに、送る先と件数と harness/parts.yml の変わる行を添えて確認を出す" do
    let(:world_options) { { gated: true, unsent: 1, parts: 2 } }
    it "確認を出す" do
      world # 先に作る（HOME の保存と復元の順を、後始末と逆にしない）
      feature = CommitWorld.new(branch: "feature", unsent: 3)
      remote = world.git(world.repo, "remote")
      branch = world.git(world.repo, "branch", "--show-current")
      parts = [Commit::Push::PARTS_FILE, "-key0: 0", "+key1: 1", "+key2: 2"]
      main_checks = {
        "git push" => [:ask, [remote, branch], 2], "git push origin main" => [:ask, [remote, branch], 2],
        "git push --all" => [:ask, [Commit::Push::ALL_BRANCHES, remote, branch], 2],
        "git push --tags" => [:pass, [], nil], "gh stack push" => [:pass, [], nil],
      }
      main_checks.each do |command, (verdict, pieces, count)|
        actual, reason = world.judge(command)
        head = reason.lines.first.to_s
        ok = pieces.all? { head.include?(it) } && (count.nil? || head.match?(/(?<!\d)#{count}(?!\d)/)) &&
             (verdict == :pass || parts.all? { reason.include?(it) })
        expect([command, actual, ok]).to eq [command, verdict, true]
      end
      feature_checks = {
        "git push --delete origin main" => [:ask, ["delete", remote, branch], 0],
        "git push origin refs/heads/*:refs/heads/*" => [:ask, ["refs/heads/*", remote, branch], nil],
        "git push origin refs/heads/*:refs/heads/main" => [:ask, ["refs/heads/*", remote, branch], nil],
        "git push origin feature:main" => [:ask, ["feature", remote, branch], 3],
        "git push -u origin feature" => [:pass, [], nil],
      }
      feature_checks.each do |command, (verdict, pieces, count)|
        actual, reason = feature.judge(command)
        head = reason.lines.first.to_s
        ok = pieces.all? { head.include?(it) } && (count.nil? || head.match?(/(?<!\d)#{count}(?!\d)/))
        expect([command, actual, ok]).to eq [command, verdict, true]
      end
      expect(feature.judge("git push origin feature:main").last).not_to include(Commit::Push::PARTS_FILE)
    ensure
      feature&.cleanup
    end
  end
end
