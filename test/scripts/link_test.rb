require "minitest/autorun"
require_relative "../support/link_sandbox"

describe "link.rb" do
  let(:sandbox) { LinkSandbox.new }

  before do
    sandbox.dotfiles_file("pkg/.config/app/conf")
  end

  after { sandbox.cleanup }

  it "パッケージのファイルを $HOME の同じ場所へリンクし、0 で終わる" do
    result = sandbox.link
    assert_equal 0, result.exit_code, result.output
    assert_includes result.stdout, "OK: ~/.config/app/conf"
    assert sandbox.home_points_at_dotfiles?(".config/app/conf", package: "pkg")
  end

  it "同じ中身の実ファイルは、リンクに置き換える" do
    sandbox.home_file(".config/app/conf", "正本\n")
    assert_equal 0, sandbox.link.exit_code
    assert sandbox.home_points_at_dotfiles?(".config/app/conf", package: "pkg")
  end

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

  it "前回張ったリンクのうち、dotfiles から消えたファイルを指す物を、空になったフォルダごと消す（PRUNE）" do
    sandbox.link
    sandbox.remove_dotfiles_file("pkg/.config/app/conf")
    result = sandbox.link
    assert_equal 0, result.exit_code, result.output
    assert_includes result.stdout, "PRUNED=1"
    refute sandbox.home_has?(".config/app")
  end

  it "PRUNE で空になったフォルダは、親も $HOME の手前まで消す" do
    sandbox.dotfiles_file("pkg/.claude/skills/old/scripts/tool.rb")
    sandbox.link
    sandbox.remove_dotfiles_file("pkg/.claude/skills/old/scripts/tool.rb")
    sandbox.remove_dotfiles_file("pkg/.config/app/conf")
    result = sandbox.link
    assert_equal 0, result.exit_code, result.output
    assert_includes result.stdout, "PRUNED=2"
    refute sandbox.home_has?(".claude")
    refute sandbox.home_has?(".config")
  end

  it "PRUNE で $HOME の中が空になっても、$HOME は残す" do
    outside_home = sandbox.folder("state")
    sandbox.link(state_home: outside_home)
    sandbox.remove_dotfiles_file("pkg/.config/app/conf")
    assert_equal 0, sandbox.link(state_home: outside_home).exit_code
    assert_empty sandbox.home_children(".")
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

  it "__pycache__・.DS_Store・*.swp はリンクしない" do
    %w[__pycache__/x.pyc .DS_Store .tool.py.swp tool.py].each { sandbox.dotfiles_file("pkg/bin/tool/#{it}") }
    assert_equal 0, sandbox.link.exit_code
    assert_equal ["tool.py"], sandbox.home_children("bin/tool")
  end

  it "docs・scripts・test・隠しフォルダはパッケージにしない" do
    %w[docs/note.md scripts/tool.rb test/tool_test.rb .git/config].each { sandbox.dotfiles_file(it) }
    assert_equal 0, sandbox.link.exit_code
    %w[note.md tool.rb tool_test.rb config].each { refute sandbox.home_has?(it) }
  end

  it "harness はパッケージにしない" do
    sandbox.dotfiles_file("harness/tools/gate/gate")
    assert_equal 0, sandbox.link.exit_code
    refute sandbox.home_has?("gate/gate")
  end

  it "パッケージの中の、harness のフォルダを指す相対リンクをたどり、中のファイルを $HOME へリンクする" do
    sandbox.dotfiles_file("harness/skills/lead/scripts/pick_name.rb", "名前を引く\n")
    sandbox.dotfiles_link("claude/.claude/skills/lead", to: "../../../harness/skills/lead")
    result = sandbox.link
    assert_equal 0, result.exit_code, result.output
    assert sandbox.home_points_at_dotfiles?(".claude/skills/lead/scripts/pick_name.rb", package: "claude")
    assert_equal "名前を引く\n", sandbox.home_text(".claude/skills/lead/scripts/pick_name.rb")
  end

  it "--help で使い方を出し、知らない引数は道具の名前つきの文で 1 で終わる" do
    assert_includes sandbox.link("--help").stdout, "usage: link.rb"
    result = sandbox.link("--what")
    assert_equal 1, result.exit_code
    assert_equal "link.rb: usage: link.rb\n", result.stderr
  end
end
