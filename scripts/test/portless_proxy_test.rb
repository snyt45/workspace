require "minitest/autorun"
require_relative "support/sandbox"

describe "portless-proxy/install.rb" do
  INSTALL = File.expand_path("../portless-proxy/install.rb", __dir__)
  PLIST = "Library/LaunchAgents/sh.portless.proxy.plist".freeze

  before do
    @sandbox = Sandbox.new
    loaded = @sandbox.path("loaded")
    @sandbox.fake_command("bin/launchctl", <<~SH)
      echo "$1" >> "#{@sandbox.path('calls')}"
      case "$1" in
        print) [ -e "#{loaded}" ] ;;
        bootout) rm "#{loaded}" ;;
        bootstrap) [ -z "$BOOTSTRAP_FAILS" ] && touch "#{loaded}" ;;
      esac
    SH
  end

  after { @sandbox.cleanup }

  def install(bootstrap_fails: false)
    env = { "HOME" => @sandbox.path("home"), "PATH" => "#{@sandbox.path('bin')}:#{ENV['PATH']}",
            "BOOTSTRAP_FAILS" => bootstrap_fails ? "1" : nil }
    @sandbox.run([INSTALL], env: env)
  end

  def launchctl_calls
    @sandbox.read("calls").split
  end

  it "plist を ~/Library/LaunchAgents に写し、launchctl bootstrap で入れる" do
    result = install
    assert_equal 0, result.exit_code, result.output
    assert_equal File.read(File.expand_path("../portless-proxy/sh.portless.proxy.plist", __dir__)), @sandbox.read("home/#{PLIST}")
    assert_equal %w[print bootstrap], launchctl_calls
  end

  it "入っていれば bootout し、消えたのを確かめてから bootstrap する" do
    FileUtils.touch(@sandbox.path("loaded"))
    result = install
    assert_equal 0, result.exit_code, result.output
    assert_equal %w[print bootout print bootstrap], launchctl_calls
  end

  it "bootstrap が失敗したら、道具の名前つきの文で 1 で止まる" do
    result = install(bootstrap_fails: true)
    assert_equal 1, result.exit_code
    assert_includes result.stderr, "install.rb: launchctl bootstrap failed"
  end

  it "--help で使い方を出す" do
    result = @sandbox.run([INSTALL, "--help"])
    assert_equal 0, result.exit_code
    assert_includes result.stdout, "usage: install.rb"
  end
end
