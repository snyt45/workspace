require_relative "../../test/spec_helper"
require_relative "git_command"

RSpec.part do
  requirement "git_command は、送る物を変える命令の後に送る命令があるかを答える" do
    it "答える" do
      after = ["git commit -m x && git push", "git push && git commit -m x && git push", "git merge a; gh stack push", "git switch b && git push", "git commit -m x && gh stack link a"]
      not_after = ["git push && git commit -m x", "git push; gh stack push", "git add . && git push", "git commit -m x"]
      expect(after.map { GitCommand.new(it, "/a").push_after_move? }).to all(be true)
      expect(not_after.map { GitCommand.new(it, "/a").push_after_move? }).to all(be false)
    end
  end
end
