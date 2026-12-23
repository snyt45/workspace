require "minitest/autorun"
require_relative "../../harness/test/sandbox"

describe "dotfiles の .wt.sh" do
  IGNORED = %w[
    harness/tools/agent-files/render/node_modules/package/index.js
    harness/guardrails/confidential/internal-words
    harness/guardrails/command/production-words
  ]
  WT = File.join(Sandbox::DOTFILES, "harness/tools/wt/wt")

  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

  it "wt new は、git が無視する3つの物を worktree に写す" do
    File.symlink(WT, sandbox.path("bin/wt"))
    main = sandbox.git_repository("repo")
    sandbox.git(main, "commit", "-q", "--allow-empty", "-m", "first")
    IGNORED.each { sandbox.write("repo/#{it}", "in main") }
    sandbox.write("repo/.wt.sh", File.read(File.join(Sandbox::DOTFILES, ".wt.sh")))

    run = sandbox.run([WT, "new", "feat-x"], env: { "HC_TERMINAL_ID" => nil }, chdir: main)

    assert run.success?, run.output
    worktree = run.json["path"]
    IGNORED.each { assert_equal "in main", File.read(File.join(worktree, it)) }
  end
end
