require "minitest/autorun"
require_relative "../harness/test/sandbox"

describe "Ruby の道具" do
  shebangs = ["#!/opt/homebrew/opt/ruby/bin/ruby", "#!/opt/homebrew/opt/ruby/bin/ruby -EUTF-8"]
  files = Dir.chdir(Sandbox::DOTFILES) { `git ls-files -z`.split("\0") }.map { File.join(Sandbox::DOTFILES, it) }
  ruby_tools = files.select { File.file?(it) && File.foreach(it).first.to_s.match?(/\A#!.*ruby/) }

  it "どれも Homebrew の Ruby を1行目に書き、そのまま実行できる" do
    assert_operator ruby_tools.size, :>, 10
    assert_equal [], ruby_tools.reject { shebangs.include?(File.foreach(it).first.chomp) && File.executable?(it) }
  end

  it "dotfiles の中で打つ ruby（mise.toml）は、Homebrew の Ruby と同じ系を使う" do
    mise = File.read(File.join(Sandbox::DOTFILES, "mise.toml"))[/^ruby = "(\d+\.\d+)/, 1]
    homebrew = `/opt/homebrew/opt/ruby/bin/ruby -e 'print RUBY_VERSION'`[/\A\d+\.\d+/]

    assert_equal homebrew, mise
  end

  it "hook とステータス行の登録に Ruby の場所を書かない（1行目に任せる）" do
    settings = File.read(File.join(Sandbox::DOTFILES, "claude/.claude/settings.json"))

    assert_equal [], settings.scan(%r{"[^"]*/bin/ruby [^"]*"})
  end
end
