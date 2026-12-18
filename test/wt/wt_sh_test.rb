require "minitest/autorun"
require_relative "../support/wt_sandbox"

describe "dotfiles の .wt.sh" do
  IGNORED = %w[
    harness/tools/agent-files/render/node_modules/package/index.js
    harness/guardrails/confidential/internal-words
    harness/guardrails/command/production-words
  ]

  let(:sandbox) { WtSandbox.new }
  after { sandbox.cleanup }

  it "wt new は、git が無視する3つの物を worktree に写す" do
    IGNORED.each { sandbox.write("repo/#{it}", "in main") }
    sandbox.recipe(File.read(File.join(Sandbox::DOTFILES, ".wt.sh")))

    run = sandbox.run([WtSandbox::WT, "new", "feat-x"], env: WtSandbox::NOT_IN_HERDR, chdir: sandbox.main)

    assert run.success?, run.output
    worktree = run.json["path"]
    IGNORED.each { assert_equal "in main", File.read(File.join(worktree, it)) }
  end
end
