require "minitest/autorun"
require_relative "support/link_world"

describe "link.rb" do
  before do
    @world = LinkWorld.new
    @world.dotfiles_file("pkg/.config/app/conf")
  end

  after { @world.cleanup }

  it "パッケージのファイルを $HOME の同じ場所へリンクし、0 で終わる" do
    result = @world.run
    assert_equal 0, result.exit_code, result.output
    assert_includes result.stdout, "OK: ~/.config/app/conf"
    assert @world.home_points_at_dotfiles?(".config/app/conf", package: "pkg")
  end

  it "同じ中身の実ファイルは、リンクに置き換える" do
    @world.home_file(".config/app/conf", "正本\n")
    assert_equal 0, @world.run.exit_code
    assert @world.home_points_at_dotfiles?(".config/app/conf", package: "pkg")
  end

  it "違う中身の実ファイルは残し、NG と数えて 1 で終わる" do
    @world.home_file(".config/app/conf", "取り込む前の変更\n")
    result = @world.run
    assert_equal 1, result.exit_code
    assert_includes result.stdout, "NG: ~/.config/app/conf (a real file with different content"
    assert_includes result.stdout, "OK=0 NG=1"
    assert_equal "link.rb: 1 files could not be linked (the NG lines above)\n", result.stderr
    assert_equal "取り込む前の変更\n", @world.home_text(".config/app/conf")
  end

  it "よそを指すリンクは、dotfiles を指すように張り直す" do
    outside = @world.outside_file("別の物\n")
    @world.home_link(".config/app/conf", to: outside)
    assert_equal 0, @world.run.exit_code
    assert @world.home_points_at_dotfiles?(".config/app/conf", package: "pkg")
    assert_equal "別の物\n", File.read(outside)
  end

  it "前回張ったリンクのうち、dotfiles から消えたファイルを指す物を、空になったフォルダごと消す（PRUNE）" do
    @world.run
    @world.remove_dotfiles_file("pkg/.config/app/conf")
    result = @world.run
    assert_equal 0, result.exit_code, result.output
    assert_includes result.stdout, "PRUNED=1"
    refute @world.home_has?(".config/app")
  end

  it "__pycache__・.DS_Store・*.swp はリンクしない" do
    %w[__pycache__/x.pyc .DS_Store .tool.py.swp tool.py].each { |name| @world.dotfiles_file("pkg/bin/tool/#{name}") }
    assert_equal 0, @world.run.exit_code
    assert_equal ["tool.py"], @world.home_children("bin/tool")
  end

  it "docs・scripts・隠しフォルダはパッケージにしない" do
    %w[docs/note.md scripts/tool.rb .git/config].each { |path| @world.dotfiles_file(path) }
    assert_equal 0, @world.run.exit_code
    %w[note.md tool.rb config].each { |name| refute @world.home_has?(name) }
  end

  it "--help で使い方を出し、知らない引数は道具の名前つきの文で 1 で終わる" do
    assert_includes @world.run("--help").stdout, "usage: link.rb"
    result = @world.run("--what")
    assert_equal 1, result.exit_code
    assert_equal "link.rb: usage: link.rb\n", result.stderr
  end
end
