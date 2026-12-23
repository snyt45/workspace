require_relative "../../test/spec_helper"
require_relative "git_command"

RSpec.part do
  requirement "git_command は、cd で変わった場所を後ろの git の命令に引き継ぎ、-C を付けた命令だけ場所を変える" do
    it "引き継ぐ" do
      commit, push = GitCommand.new("cd /a && git -C b commit -am x; git push", "/start").actions

      expect([commit.kind, commit.dir]).to eq([:commit, "/a/b"])
      expect([push.kind, push.dir]).to eq([:push, "/a"])
    end
  end

  requirement "git_command は、env に続けて打った git commit と git push を、env の無い時と同じに読む" do
    it "読む" do
      prefixed = ["env A=1 git commit -m x", "env -i A=1 git push origin main", "A=1 /usr/bin/env B=2 git push"]
      plain = ["git commit -m x", "git push origin main", "git push"]
      expect(prefixed.map { GitCommand.new(it, "/a").actions }).to eq(plain.map { GitCommand.new(it, "/a").actions })
    end
  end

  requirement "git_command は、git push に付いたリダイレクトの語を、リモートやブランチの名前として読まない" do
    it "読まない" do
      commands = [
        "git push origin feature 2>&1", "git push origin feature > /tmp/x; echo", "git push origin feature 2>&1 | tail -3",
        "git push origin feature>/tmp/x", "git push origin feature > \"$LOG_DIR\"/push.log", "git push origin feature > my\\ file",
        "git push origin feature >| log", "git push origin feature >& log", "git push origin feature 2> /dev/null",
      ]
      actions = commands.map { GitCommand.new(it, "/tmp").actions }
      expect(actions.map { |list| list.map { [it.kind, it.args] } }).to eq([[[:push, %w[origin feature]]]] * commands.size)
    end
  end

  requirement "git_command は、gh stack の送る命令を git push と別の Action として読む" do
    it "読む" do
      sends = ["gh stack push --remote fork", "gh stack submit --auto", "gh stack sync --remote=fork"]
      expect(sends.map { |command| GitCommand.new(command, "/a").actions.map { [it.kind, it.dir, it.args] } }).to eq([
        [[:stack_push, "/a", %w[--remote fork]]],
        [[:stack_push, "/a", %w[--auto]]],
        [[:stack_push, "/a", %w[--remote=fork]]]
      ])
      skipped = ["gh stack view", "gh stack init", "gh stack add b", "gh stack merge 1", "gh pr list"]
      expect(skipped.map { GitCommand.new(it, "/a").actions }).to all(eq [])
    end
  end

  requirement "git_command は、gh stack link を、引数を持つ別の Action として読む" do
    it "読む" do
      link = GitCommand.new("cd /a && gh stack link --base main x 12", "/start").actions

      expect(link.map { [it.kind, it.dir, it.args] }).to eq([[:stack_link, "/a", %w[--base main x 12]]])
    end
  end

  requirement "git_command は、actions を何度呼んでも、同じ結果を返す" do
    it "同じ" do
      git = GitCommand.new("cd a && git commit -m x", "/start")

      expect(git.actions).to eq(git.actions)
      expect(git.actions.map(&:dir)).to eq(["/start/a"])
    end
  end

  requirement "git_command は、送る物を変える命令の後に送る命令があるかを答える" do
    it "答える" do
      after = ["git commit -m x && git push", "git push && git commit -m x && git push", "git merge a; gh stack push", "git switch b && git push", "git commit -m x && gh stack link a"]
      not_after = ["git push && git commit -m x", "git push; gh stack push", "git add . && git push", "git commit -m x"]
      expect(after.map { GitCommand.new(it, "/a").push_after_move? }).to all(be true)
      expect(not_after.map { GitCommand.new(it, "/a").push_after_move? }).to all(be false)
    end
  end
end
