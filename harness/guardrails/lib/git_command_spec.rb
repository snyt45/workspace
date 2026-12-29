require_relative "../../test/spec_helper"
require_relative "git_command"

RSpec.part do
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
  requirement "git_command は、送る物を変える命令の後に送る命令があるかを答える" do
    it "答える" do
      after = ["git commit -m x && git push", "git push && git commit -m x && git push", "git merge a; gh stack push", "git switch b && git push", "git commit -m x && gh stack link a"]
      not_after = ["git push && git commit -m x", "git push; gh stack push", "git add . && git push", "git commit -m x"]
      expect(after.map { GitCommand.new(it, "/a").push_after_move? }).to all(be true)
      expect(not_after.map { GitCommand.new(it, "/a").push_after_move? }).to all(be false)
    end
  end
end
