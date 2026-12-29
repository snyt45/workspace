require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"

class WtWorld < Sandbox
  WT = File.join(DOTFILES, "harness/tools/wt/wt")

  attr_reader :main

  def initialize
    super
    File.symlink(WT, path("bin/wt"))
    @main = git_repository("repo")
    git(@main, "commit", "-q", "--allow-empty", "-m", "first")
  end

  def wt(*args, env: {}, chdir: main)
    run([path("bin/wt"), *args], env: { "HC_TERMINAL_ID" => nil }.merge(env), chdir:)
  end
end

RSpec.part do
  let(:sandbox) { WtWorld.new }
  after { sandbox.cleanup }

  requirement "wt は、new で worktree を作り、ブランチ・フォルダ・ログの場所を JSON で出す" do
    it "feat/x の JSON は、main の隣の worktrees/repo/feat-x と、git の中の wt.log を出す" do
      result = sandbox.wt("new", "feat/x")
      expect(result).to be_success, result.output
      expect(result.json).to eq(
        "branch" => "feat/x",
        "path" => sandbox.path("worktrees/repo/feat-x"),
        "wt_log" => sandbox.path("repo/.git/worktrees/feat-x/wt.log"),
      )
    end
  end

  requirement "wt は、rm で、未コミットの変更があると断り、-f なら消す" do
    it "変更があると rm は exit 1 でフォルダを残し、-f なら変更ごと消してブランチも消す" do
      expect(sandbox.wt("new", "feat/x")).to be_success
      folder = sandbox.path("worktrees/repo/feat-x")
      sandbox.write("worktrees/repo/feat-x/dirty.txt", "x\n")
      refused = sandbox.wt("rm", "feat/x")
      expect(refused.exit_code).to eq 1
      expect(File.exist?(folder)).to be true
      expect(sandbox.wt("rm", "-f", "feat/x")).to be_success
      expect(File.exist?(folder)).to be false
      expect(sandbox.git(sandbox.main, "branch", "--list", "feat/x")).to eq ""
    end
  end

  requirement "wt は、rm で、ほかに無いコミットがあるブランチを残して知らせる" do
    it "worktree でコミットしてから rm すると、フォルダは消え、ブランチは残って知らせる" do
      expect(sandbox.wt("new", "feat/x")).to be_success
      sandbox.git(sandbox.path("worktrees/repo/feat-x"), "commit", "-q", "--allow-empty", "-m", "only here")
      removed = sandbox.wt("rm", "feat/x")
      expect(removed).to be_success, removed.output
      expect(removed.stderr).to include "kept branch feat/x: it has commits that exist nowhere else"
      expect(File.exist?(sandbox.path("worktrees/repo/feat-x"))).to be false
      expect(sandbox.git(sandbox.main, "branch", "--list", "feat/x")).to include "feat/x"
    end
  end

  requirement "wt は、rm で、main のブランチを断り、main を消さない" do
    it "main を -f 付きで消そうとしても exit 1 で、main のブランチとフォルダは残る" do
      refused = sandbox.wt("rm", "-f", "main")
      expect(refused.exit_code).to eq 1
      expect(Dir.exist?(sandbox.main)).to be true
      expect(sandbox.git(sandbox.main, "branch", "--list", "main")).to include "main"
    end
  end
end
