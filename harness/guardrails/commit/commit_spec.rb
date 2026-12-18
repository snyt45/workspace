require_relative "../../spec_helper"
require_relative "../../../test/support/gate_sandbox"

RSpec.part do
  let(:sandbox) { GateSandbox.new }
  after { sandbox.cleanup }

  def stops(command)
    result = sandbox.guard(command)
    expect(result.exit_code).to eq(2), "止まらなかった: #{command}"
    expect(result.stderr).to start_with("【guardrails/commit】")
    expect(result.stderr).to include("step")
  end

  def passes(command)
    result = sandbox.guard(command)
    expect(result.exit_code).to eq(0), "止まった: #{command}\n#{result.stderr}"
  end

  requirement "gate が開いている間、コミットは gate ok だけがする" do
    before { sandbox.start("app/**") }

    it "コミットを止める（オプション付き・続けて打つ形も）" do
      stops "git commit -m x"
      stops "git -C #{sandbox.repo} commit -am x"
      stops "git add . && git commit -m x"
    end

    it "gate 自身は通す（ok がコミットする）" do
      passes "gate ok"
    end
  end

  requirement "gate が開いていない時と、コミット以外の操作の邪魔をしない" do
    it "gate が開いている間でも、コミット以外の git と、commit という語を引数に含むだけの git は通す" do
      sandbox.start("app/**")
      passes "git status"
      passes "git log --grep commit"
    end

    it "gate が開いていなければ、コミットを通す" do
      passes "git commit -m x"
    end

    it "gate を閉じた後は、コミットを通す" do
      sandbox.start("app/**")
      sandbox.gate("abort")
      passes "git commit -m x"
    end

    it "git のフォルダでなければ通す" do
      result = sandbox.run_ruby(GateSandbox::HOOK, input: { "tool_input" => { "command" => "git commit" }, "cwd" => sandbox.root }.to_json)
      expect(result.exit_code).to eq 0
    end
  end
end
