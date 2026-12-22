require_relative "../../test/spec_helper"
require_relative "git_command"

RSpec.part do
  requirement "git_command は、cd で変わった場所を後ろの git の命令に引き継ぎ、-C を付けた命令だけ場所を変える" do
    it "引き継ぐ" do
      commit, push = GitCommand.new("cd /a && git -C b commit -am x; git push", "/start").actions

      expect([commit.kind, commit.dir, commit.all]).to eq([:commit, "/a/b", true])
      expect([push.kind, push.dir]).to eq([:push, "/a"])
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

  requirement "git_command は、actions を何度呼んでも、同じ結果を返す" do
    it "同じ" do
      git = GitCommand.new("cd a && git commit -m x", "/start")

      expect(git.actions).to eq(git.actions)
      expect(git.actions.map(&:dir)).to eq(["/start/a"])
    end
  end
end
