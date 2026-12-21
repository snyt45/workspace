require_relative "../../test/spec_helper"
require_relative "git_command"

RSpec.part do
  requirement "GitCommand は、cd で変わった場所を後ろの git の命令に引き継ぎ、-C はその命令だけの場所にする" do
    it "引き継ぐ" do
      commit, push = GitCommand.new("cd /a && git -C b commit -am x; git push", "/start").actions

      expect([commit.kind, commit.dir, commit.all]).to eq([:commit, "/a/b", true])
      expect([push.kind, push.dir]).to eq([:push, "/a"])
    end
  end

  requirement "GitCommand は、同じ物に何度 actions を呼んでも、同じ結果を返す" do
    it "同じ" do
      git = GitCommand.new("cd a && git commit -m x", "/start")

      expect(git.actions).to eq(git.actions)
      expect(git.actions.map(&:dir)).to eq(["/start/a"])
    end
  end
end
