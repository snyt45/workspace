require "minitest/autorun"
require_relative "../support/link_sandbox"

describe "link.rb" do
  let(:sandbox) { LinkSandbox.new }

  before do
    sandbox.dotfiles_file("pkg/.config/app/conf")
  end

  after { sandbox.cleanup }

  it "違う中身の実ファイルは残し、NG と数えて 1 で終わる" do
    sandbox.home_file(".config/app/conf", "取り込む前の変更\n")
    result = sandbox.link
    assert_equal 1, result.exit_code
    assert_includes result.stdout, "NG: ~/.config/app/conf (a real file with different content"
    assert_includes result.stdout, "OK=0 NG=1"
    assert_equal "link.rb: 1 files could not be linked (the NG lines above)\n", result.stderr
    assert_equal "取り込む前の変更\n", sandbox.home_text(".config/app/conf")
  end

  it "よそを指すリンクは、dotfiles を指すように張り直す" do
    outside = sandbox.outside_file("別の物\n")
    sandbox.home_link(".config/app/conf", to: outside)
    assert_equal 0, sandbox.link.exit_code
    assert sandbox.home_points_at_dotfiles?(".config/app/conf", package: "pkg")
    assert_equal "別の物\n", File.read(outside)
  end

  it "PRUNE で空になったフォルダの親に物があれば、その親から上は残す" do
    sandbox.dotfiles_file("pkg/.claude/skills/old/scripts/tool.rb")
    sandbox.home_file(".claude/skills/mine/note.md", "自分の物\n")
    sandbox.link
    sandbox.remove_dotfiles_file("pkg/.claude/skills/old/scripts/tool.rb")
    assert_equal 0, sandbox.link.exit_code
    assert_equal ["mine"], sandbox.home_children(".claude/skills")
    assert_equal "自分の物\n", sandbox.home_text(".claude/skills/mine/note.md")
  end

  it "PRUNE で $HOME の中が空になっても、$HOME は残す" do
    outside_home = sandbox.folder("state")
    sandbox.link(state_home: outside_home)
    sandbox.remove_dotfiles_file("pkg/.config/app/conf")
    assert_equal 0, sandbox.link(state_home: outside_home).exit_code
    assert_empty sandbox.home_children(".")
  end
end
