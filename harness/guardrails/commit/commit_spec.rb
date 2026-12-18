require_relative "../../spec_helper"
require_relative "../../../test/support/gate_sandbox"

RSpec.part do
  let(:sandbox) { GateSandbox.new }
  after { sandbox.cleanup }

  def stops(command, cwd: nil)
    result = cwd ? sandbox.guard(command, cwd:) : sandbox.guard(command)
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

    it "; | && の後ろ、環境変数を前に置く形、( ) で囲む形、-c を付けた形も止める" do
      stops "git add . ; git commit -m x"
      stops "echo ok | git commit -F -"
      stops "GIT_AUTHOR_NAME=x git commit -m x"
      stops "(git commit -m x)"
      stops "git -c user.name=x commit -m x"
    end

    it "if・for・{ }・! ・time・command・パス付きの git など、前に語が付く形も止める" do
      stops "if true; then git commit -m x; fi"
      stops "for f in a b; do git commit -m $f; done"
      stops "{ git commit -m x; }"
      stops "! git commit -m x"
      stops "time git commit -m x"
      stops "command git commit -m x"
      stops "/usr/bin/git commit -m x"
    end

    it "コメントの中の ' や、算術の << があっても、後ろのコミットを見失わない" do
      stops "ls # don't\ngit commit -m x"
      stops "echo $((1 << 2))\ngit commit -m x"
    end

    it "読み切れない命令（引用符が閉じない・heredoc の区切り語が無い）は、止める側に倒す" do
      stops "git commit -m 'it"
      stops "cat <<EOF\nnotes\ngit commit -m x"
    end

    it "打つ先が自分のリポジトリなら、別のフォルダから -C で打っても止める" do
      stops "git -C #{sandbox.repo} commit -m x", cwd: sandbox.root
    end
  end

  requirement "gate が開いていない時と、コミット以外の操作の邪魔をしない" do
    it "gate が開いている間でも、コミット以外の git と、commit という語を引数に含むだけの git は通す" do
      sandbox.start("app/**")
      passes "git status"
      passes "git log --grep commit"
    end

    it "引用符の中に git commit という字があるだけなら通す" do
      sandbox.start("app/**")
      passes %(echo "run git commit after ok")
      passes "echo 'git commit' > /dev/null"
      passes %(git log --grep "git commit")
    end

    it "heredoc の本文にある git commit（行の途中も、行の頭も）は通す" do
      sandbox.start("app/**")
      passes "cat <<'EOF' > memo.md\nnext: git commit -m x\ngit commit -m y\nEOF"
      passes "cat <<-EOF\n\tgit commit\n\tEOF\nls"
    end

    it "heredoc の後ろの本当のコミットは止める" do
      sandbox.start("app/**")
      stops "cat <<EOF > memo.md\nnotes\nEOF\ngit commit -m x"
    end

    it "打つ先が別のリポジトリなら、このリポジトリの gate では止めない" do
      sandbox.start("app/**")
      other = sandbox.git_repository("other")
      passes "git -C #{other} commit -m x"
      passes "cd #{other} && git commit -m x"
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
