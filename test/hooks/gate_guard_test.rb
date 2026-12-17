require "minitest/autorun"
require_relative "../support/gate_sandbox"

describe "gate_guard" do
  let(:sandbox) { GateSandbox.new }
  after { sandbox.cleanup }

  def assert_stops(command)
    result = sandbox.guard(command)
    assert_equal 2, result.exit_code, "止まらなかった: #{command}"
    assert result.stderr.start_with?("【hook gate_guard】"), result.stderr
    assert_includes result.stderr, "step"
  end

  def assert_passes(command)
    result = sandbox.guard(command)
    assert_equal 0, result.exit_code, "止まった: #{command}\n#{result.stderr}"
  end

  describe "gate が開いている間" do
    before { sandbox.start("app/**") }

    it "git commit を止める（オプション付き・続けて打つ形も）" do
      assert_stops "git commit -m x"
      assert_stops "git -C #{sandbox.repo} commit -am x"
      assert_stops "git add . && git commit -m x"
    end

    it "commit 以外の git と、commit という語を引数に含むだけの git は通す" do
      assert_passes "git status"
      assert_passes "git log --grep commit"
    end

    it "gate 自身は通す（ok がコミットする）" do
      assert_passes "gate ok"
    end
  end

  describe "gate が開いていない間" do
    it "git commit を通す" do
      assert_passes "git commit -m x"
    end

    it "閉じた後は通す" do
      sandbox.start("app/**")
      sandbox.gate("abort")
      assert_passes "git commit -m x"
    end
  end

  it "git のフォルダでなければ通す" do
    result = sandbox.run_ruby(GateSandbox::HOOK, input: { "tool_input" => { "command" => "git commit" }, "cwd" => sandbox.root }.to_json)
    assert_equal 0, result.exit_code
  end
end
