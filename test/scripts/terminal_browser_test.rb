require "minitest/autorun"
require "digest"
require_relative "../../harness/test/sandbox"

describe "terminal_browser.rb" do
  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

  let(:archive) do
    sandbox.write("release/terminal-browser/VERSION", "v0.19.0\n")
    %w[bin/terminal-browser electron/terminal-browser.app/Contents/MacOS/terminal-browser].each do |launcher|
      sandbox.write("release/terminal-browser/#{launcher}", "#!/bin/sh\ntouch #{sandbox.path('started')}\n", executable: true)
    end
    result = sandbox.run(["tar", "-czf", sandbox.path("release.tar.gz"), "-C", sandbox.path("release"), "terminal-browser"])
    assert_equal 0, result.exit_code, result.output
    sandbox.path("release.tar.gz")
  end

  let(:installed) { sandbox.path("share/0.19.0") }

  def install(url: "file://#{archive}", sha256: Digest::SHA256.file(archive).hexdigest, versions: sandbox.path("share"))
    env = { "TERMINAL_BROWSER_DIR" => versions, "TERMINAL_BROWSER_URL" => url, "TERMINAL_BROWSER_SHA256" => sha256,
            "TMPDIR" => sandbox.folder("tmp") }
    sandbox.run_ruby(File.join(Sandbox::DOTFILES, "scripts/terminal_browser.rb"), env:)
  end

  def leftovers = Dir.glob(["share/**/*", "tmp/terminal-browser-*"], base: sandbox.root)

  it "版のフォルダに、実行の印を保って展開し、terminal-browser は起動しない" do
    result = install

    assert_equal 0, result.exit_code, result.output
    assert_equal "v0.19.0\n", File.read(File.join(installed, "VERSION"))
    assert File.executable?(File.join(installed, "bin/terminal-browser"))
    refute_path_exists sandbox.path("started")
    assert_equal ["share/0.19.0"], leftovers.grep(%r{\A(share/[^/]+|tmp/.*)\z})
  end

  it "行き先を指定しなければ、ホームの .local/share の下の版のフォルダに入れる" do
    result = install(versions: nil)

    assert_equal 0, result.exit_code, result.output
    assert_path_exists File.join(Dir.home, ".local/share/terminal-browser-dist/0.19.0/VERSION")
  end

  it "SHA-256 が違えば、何も入れずに 1 で終わる" do
    result = install(sha256: "0" * 64)

    assert_equal 1, result.exit_code
    assert_includes result.stderr, "SHA-256 mismatch"
    assert_empty leftovers
  end

  it "落とせなければ、何も残さずに 1 で終わる" do
    result = install(url: "file://#{sandbox.path('missing.tar.gz')}")

    assert_equal 1, result.exit_code
    assert_empty leftovers
  end

  it "展開の途中で失敗したら、半端な物を残さない" do
    archive
    sandbox.fake_command("tar", exit_code: 1, then_ruby: 'Dir.mkdir(File.join(ARGV.last, "terminal-browser"))')
    result = install

    assert_equal 1, result.exit_code
    assert_empty leftovers
  end

  it "展開の途中で止められたら、半端な物を残さない" do
    archive
    sandbox.fake_command("tar", then_ruby: 'Dir.mkdir(File.join(ARGV.last, "terminal-browser")); Process.kill("TERM", Process.ppid); sleep 0.5')
    result = install

    refute_equal 0, result.exit_code
    assert_equal 1, sandbox.calls("tar").size
    assert_empty leftovers
  end

  it "もう入っていれば、何も落とさずに終わる" do
    sandbox.folder("share/0.19.0")
    sandbox.fake_command("curl", exit_code: 1)
    result = install

    assert_equal 0, result.exit_code, result.output
    assert_includes result.stdout, "already installed"
    assert_empty sandbox.calls("curl")
  end
end
