require "minitest/autorun"
require_relative "support/sandbox"

describe "link.rb" do
  LINK = File.expand_path("../link.rb", __dir__)
  CONF = ".config/app/conf".freeze

  before do
    @sandbox = Sandbox.new
    @source = @sandbox.write("dotfiles/pkg/#{CONF}", "正本\n")
    @dest = @sandbox.path("home", CONF)
    FileUtils.mkdir_p(@sandbox.path("home"))
  end

  after { @sandbox.cleanup }

  def link
    env = { "HOME" => @sandbox.path("home"), "DOTFILES_DIR" => @sandbox.path("dotfiles"), "XDG_STATE_HOME" => nil }
    @sandbox.run([LINK], env: env)
  end

  it "パッケージのファイルを $HOME の同じ場所へリンクし、0 で終わる" do
    result = link
    assert_equal 0, result.exit_code, result.output
    assert_includes result.stdout, "OK=1 NG=0"
    assert_equal @source, File.readlink(@dest)
  end

  it "同じ中身の実ファイルは、リンクに置き換える" do
    @sandbox.write("home/#{CONF}", "正本\n")
    result = link
    assert_equal 0, result.exit_code, result.output
    assert File.symlink?(@dest)
  end

  it "違う中身の実ファイルは残し、NG と数えて 1 で終わる" do
    @sandbox.write("home/#{CONF}", "取り込む前の変更\n")
    result = link
    assert_equal 1, result.exit_code
    assert_includes result.stdout, "NG(実ファイルの中身が違う。先に dotfiles へ取り込む): ~/#{CONF}"
    assert_equal "取り込む前の変更\n", File.read(@dest)
  end

  it "よそを指すリンクは、dotfiles を指すように張り直す" do
    other = @sandbox.write("other", "別の物\n")
    FileUtils.mkdir_p(File.dirname(@dest))
    File.symlink(other, @dest)
    assert_equal 0, link.exit_code
    assert_equal @source, File.readlink(@dest)
    assert_equal "別の物\n", File.read(other)
  end

  it "前回張ったリンクのうち、dotfiles から消えたファイルを指す物を消す（PRUNE）" do
    assert_equal 0, link.exit_code
    File.delete(@source)
    result = link
    assert_equal 0, result.exit_code, result.output
    assert_includes result.stdout, "PRUNED=1"
    refute File.symlink?(@dest)
  end

  it "__pycache__・.DS_Store・*.swp はリンクしない" do
    @sandbox.write("dotfiles/pkg/bin/tool/__pycache__/x.pyc", "x")
    @sandbox.write("dotfiles/pkg/bin/tool/.DS_Store", "x")
    @sandbox.write("dotfiles/pkg/bin/tool/.tool.py.swp", "x")
    @sandbox.write("dotfiles/pkg/bin/tool/tool.py", "print()\n")
    result = link
    assert_includes result.stdout, "OK=2 NG=0"
    assert_equal ["tool.py"], Dir.children(@sandbox.path("home/bin/tool"))
  end

  it "docs・scripts・隠しフォルダはパッケージにしない" do
    @sandbox.write("dotfiles/docs/note.md", "x")
    @sandbox.write("dotfiles/scripts/tool.rb", "x")
    @sandbox.write("dotfiles/.git/config", "x")
    result = link
    assert_includes result.stdout, "OK=1 NG=0"
  end

  it "--help で使い方を出す" do
    result = @sandbox.run([LINK, "--help"])
    assert_equal 0, result.exit_code
    assert_includes result.stdout, "usage: link.rb"
  end
end
