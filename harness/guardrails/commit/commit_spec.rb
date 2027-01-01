require "json"
require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"
require_relative "../../tools/gate/work"

class CommitWorld < Sandbox
  attr_reader :repo

  def initialize(gated: false, open: false, branch: "main")
    super()
    @repo = repository("repo", gated)
    git(root, "init", "-q", "--bare", "-b", "main", @origin = path("origin.git"))
    git(@repo, "remote", "add", "origin", @origin)
    git(@repo, "push", "-q", "origin", "main")
    git(@repo, "remote", "set-head", "origin", "main")
    git(@repo, "checkout", "-q", "-b", branch) unless branch == "main"
    open_gate if open
  end

  def judge(command, cwd: @repo, env: {}) = hook_result({ tool_input: { command: }, cwd: }, env)

  def commit_file(relative, text, message = relative)
    write("repo/#{relative}", text)
    git(@repo, "add", relative)
    git(@repo, "commit", "-q", "-m", message)
    git(@repo, "rev-parse", "HEAD")
  end

  def short(commit) = git(@repo, "rev-parse", "--short", commit)

  def ok_record_of(commit, with_attempt: true)
    record = { "outcome" => "ok", "commit" => commit }
    if with_attempt
      record["attempts"] = [{ "head" => git(@repo, "rev-parse", "#{commit}^"), "tree" => git(@repo, "rev-parse", "#{commit}^{tree}") }]
    end
    record
  end

  def write_gate_log(*records)
    path = File.join(@repo, ".git/gate/log.jsonl")
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, records.map { "#{JSON.generate(it)}\n" }.join)
  end

  def repository(name, gated)
    dir = git_repository(name)
    write("#{name}/a.txt", "a")
    write("#{name}/.gate", "check:\n  - run: harness/test/run\n    when: harness/**\n") if gated
    git(dir, "add", ".")
    git(dir, "commit", "-q", "-m", "first")
    dir
  end

  private

  def hook_result(payload, env = {})
    result = run_ruby(File.join(Sandbox::DOTFILES, "harness/guardrails/hook"), "commit", input: payload.to_json, env: { "HC_TERMINAL_ID" => nil }.merge(env))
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
  requirement "commit は、仕事のリポジトリで gate ok の記録と patch-id が一致しないコミットを送る git push で番号と題を並べた確認を出す" do
    let(:world_options) { { branch: "feature" } }
    it "確認を出す" do
      approved = world.commit_file("approved.txt", "ok\n", "ok の変更")
      bad = world.commit_file("bad.txt", "bad\n", "未承認の変更")
      world.write_gate_log(world.ok_record_of(approved))
      verdict, reason = world.judge("git push origin feature")
      expect(verdict).to eq :ask
      expect(reason).to include("- #{world.short(bad)} 未承認の変更")
      expect(reason).not_to include("ok の変更")
      world.git(world.repo, "tag", "bad-tag", bad)
      verdict, reason = world.judge("git push origin --tags")
      expect(verdict).to eq :ask
      expect(reason).to include("- #{world.short(bad)} 未承認の変更")
      world.git(world.repo, "checkout", "-q", "main")
      main_bad = world.commit_file("main.txt", "main\n", "main の未承認")
      verdict, reason = world.judge("git push origin main")
      expect(verdict).to eq :ask
      expect(reason).to include("- #{world.short(main_bad)} main の未承認")
    end
  end
  requirement "commit は、作業者の端末とラベルを読めない端末で送るコマンドを打つと止めてリードに報告させ、ほかの Bash と作業者でない端末は今までどおり返す" do
    it "止める" do
      world.fake_command("hc", replies: { "get T2 --json" => '{"labels":{"lead":"T1"}}', "get T3 --json" => '{"labels":{}}' })
      worker = { "HC_TERMINAL_ID" => "T2" }
      expect(world.judge("git status", env: worker).first).to eq :pass
      expect(world.calls("hc")).to be_empty
      commands = ["git push origin main", "gh pr create --title x", "gh pr new --title x", "gh stack push", "gh stack submit", "gh stack sync", "gh stack link feature"]
      answers = commands.map { |command| world.judge(command, env: worker) }
      expect(answers.map(&:first)).to eq [:stop] * commands.size
      expect(answers.map(&:last)).to all(include("report to the lead"))
      verdict, reason = world.judge("git push origin main", env: { "HC_TERMINAL_ID" => "T4" })
      expect(verdict).to eq :stop
      expect(reason).to include("could not read the terminal label", "report to the lead")
      expect(world.judge("git push origin main", env: { "HC_TERMINAL_ID" => "T3" }).first).to eq :pass
      expect(world.judge("git push origin main").first).to eq :pass
    end
  end
  requirement "commit は、仕事のリポジトリで gh pr create や gh stack の送る命令が送るコミットが gate ok の記録と違えば同じ確認を出す" do
    let(:world_options) { { branch: "feature" } }
    it "同じ確認を出す" do
      base = world.git(world.repo, "rev-parse", "main")
      world.commit_file("bad.txt", "bad\n", "未承認の変更")
      world.write_gate_log(world.ok_record_of(base, with_attempt: false))
      world.fake_command("gh", replies: { "stack view" => JSON.generate("branches" => [{ "name" => "feature" }]) })
      push_reason = world.judge("git push origin feature").last
      commands = ["gh pr create --title x", "gh pr new --title x", "gh stack push", "gh stack submit", "gh stack sync", "gh stack link feature"]
      expect(commands.map { world.judge(it) }).to all(eq [:ask, push_reason])
    end
  end
  requirement "commit は、送るコミットか ok の記録を調べられない時は、調べられなかった理由を書いた確認を出す" do
    let(:world_options) { { branch: "feature" } }
    it "確認を出す" do
      bad = world.commit_file("bad.txt", "bad\n", "未承認の変更")
      world.write("repo/.git/gate/log.jsonl", "{broken\n")
      verdict, reason = world.judge("git push origin feature")
      expect(verdict).to eq :ask
      expect(reason).to include("log.jsonl")
      File.delete(File.join(world.repo, ".git/objects", bad[0, 2], bad[2..]))
      verdict, reason = world.judge("git push origin feature")
      expect(verdict).to eq :ask
      expect(reason).to include("could not list commits")
    end
  end
  requirement "commit は、gh stack の送る命令で送り先のブランチに手元に無いコミットがあると、番号・作者・題を並べた確認を出す" do
    let(:world_options) { { branch: "feature" } }
    it "確認を出す" do
      world.commit_file("mine.txt", "mine\n", "自分の変更")
      world.git(world.repo, "push", "-q", "origin", "feature")
      other = world.path("other")
      world.git(world.root, "clone", "-q", world.path("origin.git"), other)
      world.git(other, "checkout", "-q", "feature")
      world.write("other/theirs.txt", "theirs\n")
      world.git(other, "add", "theirs.txt")
      world.git(other, "commit", "-q", "-m", "他人の変更", env: { "GIT_AUTHOR_NAME" => "花子" })
      theirs = world.git(other, "rev-parse", "--short", "HEAD")
      world.git(other, "push", "-q", "origin", "feature")
      world.fake_command("gh", replies: { "stack view" => JSON.generate("branches" => [{ "name" => "feature" }]) })
      commands = ["gh stack push", "gh stack submit", "gh stack sync"]
      answers = commands.map { world.judge(it) }
      expect(answers.map(&:first)).to eq [:ask] * commands.size
      expect(answers.first.last).to include(theirs, "花子", "他人の変更")
      expect(world.judge("gh stack link feature").first).to eq :pass
    end
  end
  requirement "commit は、送り先のコミットが手元に前にあった物か同じ差分なら確認を出さず、送り先にまだ無いブランチも数えない" do
    let(:world_options) { { branch: "feature" } }
    it "確認を出さない" do
      world.commit_file("old.txt", "old\n", "積み直す前")
      world.git(world.repo, "push", "-q", "origin", "feature")
      world.git(world.repo, "reset", "-q", "--hard", "HEAD~1")
      world.commit_file("new.txt", "new\n", "別の変更")
      world.git(world.repo, "checkout", "-q", "-b", "picked", "main")
      other = world.path("other")
      world.git(world.root, "clone", "-q", world.path("origin.git"), other)
      world.git(other, "checkout", "-q", "-b", "picked")
      world.write("other/picked.txt", "picked\n")
      world.git(other, "add", "picked.txt")
      world.git(other, "commit", "-q", "-m", "取り込む変更")
      theirs = world.git(other, "rev-parse", "HEAD")
      world.git(other, "push", "-q", "origin", "picked")
      world.git(world.repo, "fetch", "-q", "origin")
      world.git(world.repo, "cherry-pick", theirs)
      world.git(world.repo, "checkout", "-q", "-b", "brand-new", "main")
      world.fake_command("gh", replies: { "stack view" => JSON.generate("branches" => [{ "name" => "feature" }, { "name" => "picked" }, { "name" => "brand-new" }]) })
      expect(world.judge("gh stack push").first).to eq :pass
    end
  end
  requirement "commit は、スタックのブランチや送り先を調べられないと、調べられなかった理由を書いた確認を出す" do
    let(:world_options) { { branch: "feature" } }
    it "確認を出す" do
      world.fake_command("gh", exit_code: 1)
      verdict, reason = world.judge("gh stack push")
      expect(verdict).to eq :ask
      expect(reason).to include("could not check", "gh stack view failed")
      world.fake_command("gh", replies: { "stack view" => JSON.generate("branches" => [{ "name" => "feature" }]) })
      FileUtils.rm_rf(world.path("origin.git"))
      verdict, reason = world.judge("gh stack push")
      expect(verdict).to eq :ask
      expect(reason).to include("could not check", "origin")
    end
  end
end
