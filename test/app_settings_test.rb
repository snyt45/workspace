require "minitest/autorun"
require_relative "../harness/test/sandbox"

describe "アプリの設定" do
  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

  it "git は .claude/.cc-writes/ の下のファイルだけを、未追跡のファイルとして出さない" do
    repository = sandbox.git_repository("repo")
    sandbox.write("repo/.claude/.cc-writes/note", "")
    sandbox.write("repo/.claude/rules.md", "")
    shown = sandbox.run(%w[git status --porcelain --untracked-files=all], chdir: repository,
                        env: { "XDG_CONFIG_HOME" => File.join(Sandbox::DOTFILES, "git/.config") })
    assert_equal ["?? .claude/rules.md"], shown.stdout.lines(chomp: true)
  end
end
