require_relative "../../spec_helper"
require_relative "../../../test/support/confidential_sandbox"

RSpec.part do
  let(:sandbox) { ConfidentialSandbox.new }
  let(:token) { ConfidentialSandbox::FAKE_TOKEN }
  let(:word) { ConfidentialSandbox::INTERNAL_WORD }
  after { sandbox.cleanup }

  def found(result, says)
    expect(result.exit_code).to eq(1), result.output
    expect(sandbox.findings(result).map { it["text"] }.join("\n")).to include(says)
    expect(result.output).not_to include(token)
  end

  def reason_of(out) = out.dig("hookSpecificOutput", "permissionDecisionReason")

  def denied(out, says: "")
    expect(out).not_to be_nil, "止まらなかった"
    expect(out.dig("hookSpecificOutput", "permissionDecision")).to eq "deny"
    expect(reason_of(out)).to start_with("【guardrails/confidential】")
    expect(reason_of(out)).to include(says)
  end

  def passed(out, note: nil)
    if note
      expect(out.to_h["systemMessage"].to_s).to include(note)
    else
      expect(out).to be_nil, "止まった/出力があった: #{out}"
    end
    expect(out&.dig("hookSpecificOutput", "permissionDecision")).not_to eq "deny"
  end

  requirement "鍵（秘匿情報）が入った差分を、コミットにも push にも入れない" do
    it "scan は、ステージした鍵を、ファイル・行・種類だけ返して見つけた印（終了コード 1）にする" do
      sandbox.stage("config.rb", "# 設定\nTOKEN = \"#{token}\"\n")
      result = sandbox.scan("staged")
      found result, "config.rb:2（github-pat）"
      expect(sandbox.findings(result).map { it["kind"] }).to eq ["secret"]
    end

    it "scan は、鍵が無ければ何も返さず、終了コード 0 にする" do
      sandbox.stage("a.rb", "x = 1\n")
      result = sandbox.scan("staged")
      expect(result.exit_code).to eq(0), result.output
      expect(result.stdout).to be_empty
    end

    it "scan の tracked は、ステージしていない追跡ファイルの変更も調べる" do
      sandbox.commit("config.rb", "TOKEN = nil\n")
      sandbox.write("repo/config.rb", "TOKEN = \"#{token}\"\n")
      found sandbox.scan("tracked"), "config.rb:1"
    end

    it "scan の range は、コミットの範囲にある鍵を調べる" do
      sandbox.commit("README.md", "clean\n")
      sandbox.commit("config.rb", "TOKEN = \"#{token}\"\n")
      found sandbox.scan("range", "HEAD~1..HEAD"), "config.rb:1"
      expect(sandbox.scan("range", "HEAD..HEAD").exit_code).to eq 0
    end

    it "scan の files は、未追跡のファイルも作業ツリーのまま調べる" do
      sandbox.write("repo/new.rb", "TOKEN = \"#{token}\"\n")
      found sandbox.scan("files", "new.rb"), "new.rb:1"
    end

    it "scan の files は、調べる物が無い・消えたファイルだけなら、何も返さず終了コード 0 にする" do
      expect(sandbox.scan("files").exit_code).to eq 0
      expect(sandbox.scan("files", "gone.rb").exit_code).to eq 0
    end

    it "hook は、ステージした鍵を止め、ファイル・行・種類だけ返す（値は返さない）" do
      sandbox.stage("config.rb", "# 設定\nTOKEN = \"#{token}\"\n")
      out = sandbox.check("git commit -m x")
      denied out, says: "config.rb:2"
      expect(reason_of(out)).to include("github-pat")
      expect(out.to_json).not_to include(token)
    end

    it "hook は、git -C と && でつないだ commit も調べる" do
      sandbox.stage("config.rb", "TOKEN = \"#{token}\"\n")
      denied sandbox.check("git -C #{sandbox.repo} commit -m x", cwd: sandbox.root)
      denied sandbox.check("cd #{sandbox.repo} && git add . && git commit -m x", cwd: sandbox.root, session_id: "s2")
    end

    it "hook は、commit -a のとき、ステージしていない追跡ファイルの変更も調べる" do
      sandbox.commit("config.rb", "TOKEN = nil\n")
      sandbox.write("repo/config.rb", "TOKEN = \"#{token}\"\n")
      denied sandbox.check("git commit -am x"), says: "config.rb:1"
    end

    it "hook は、; | の後ろ、環境変数を前に置く形、( ) で囲む形、heredoc の後ろの commit も調べる" do
      sandbox.stage("config.rb", "TOKEN = \"#{token}\"\n")
      ["ls ; git commit -m x", "echo ok | git commit -F -", "GIT_AUTHOR_NAME=x git commit -m x", "(git commit -m x)",
       "cat <<EOF > memo.md\nnotes\nEOF\ngit commit -m x"].each_with_index do |command, i|
        denied sandbox.check(command, session_id: "form#{i}"), says: "config.rb:1"
      end
    end

    it "hook は、前に語が付く形、コメントの中の ' や算術の << があっても見失う形、読み切れない命令も調べる" do
      sandbox.stage("config.rb", "TOKEN = \"#{token}\"\n")
      ["if true; then git commit -m x; fi", "{ git commit -m x; }", "! git commit -m x", "/usr/bin/git commit -m x",
       "ls # don't\ngit commit -m x", "echo $((1 << 2))\ngit commit -m x", "git commit -m 'it"].each_with_index do |command, i|
        denied sandbox.check(command, session_id: "prefix#{i}"), says: "config.rb:1"
      end
    end

    it "hook は、鍵が無ければ通す" do
      sandbox.stage("a.rb", "x = 1\n")
      passed sandbox.check("git commit -m x")
    end

    it "hook は、push で上流との差にある鍵を止める" do
      sandbox.with_upstream
      sandbox.commit("config.rb", "TOKEN = \"#{token}\"\n")
      denied sandbox.check("git push"), says: "config.rb:1"
    end

    it "hook は、送る物が無ければ push を通す" do
      sandbox.with_upstream
      passed sandbox.check("git push")
    end

    it "hook は、上流が無い push で、main との差を見る" do
      sandbox.commit("README.md", "clean\n")
      sandbox.git(sandbox.repo, "switch", "-q", "-c", "topic")
      sandbox.commit("config.rb", "TOKEN = \"#{token}\"\n")
      denied sandbox.check("git push -u origin topic")
    end
  end

  requirement "公開リポジトリに、社外秘の語を入れない" do
    before do
      sandbox.internal_words("# 社内の語\n#{word}\n")
      sandbox.stage("doc.md", "概要\n#{word}の設計\n")
    end

    it "scan は、公開リポジトリでは社内の語を行まで示して見つける" do
      sandbox.visibility("PUBLIC")
      found sandbox.scan("staged"), "doc.md:2"
    end

    it "scan の files でも、公開リポジトリでは社内の語を行まで示して見つける" do
      sandbox.visibility("PUBLIC")
      found sandbox.scan("files", "doc.md"), "doc.md:2"
    end

    it "scan は、非公開リポジトリでは見ない" do
      sandbox.visibility("PRIVATE")
      expect(sandbox.scan("staged").exit_code).to eq 0
    end

    it "hook は、公開リポジトリでは社内の語を止める（行まで示す）" do
      sandbox.visibility("PUBLIC")
      denied sandbox.check("git commit -m x"), says: "doc.md:2"
    end

    it "hook は、非公開リポジトリでは見ない" do
      sandbox.visibility("PRIVATE")
      passed sandbox.check("git commit -m x")
    end

    it "語の一覧が無ければ、scan は gh も呼ばない" do
      sandbox.internal_words("")
      sandbox.visibility("PUBLIC")
      sandbox.scan("staged")
      expect(sandbox.calls("gh")).to be_empty
    end

    it "語の一覧が無ければ、hook は gh も呼ばず通す" do
      sandbox.internal_words("")
      sandbox.visibility("PUBLIC")
      passed sandbox.check("git commit -m x")
      expect(sandbox.calls("gh")).to be_empty
    end

    it "公開か非公開かは短い間だけ覚えて、scan は gh を呼び直さない" do
      sandbox.visibility("PUBLIC")
      2.times { sandbox.scan("staged") }
      expect(sandbox.calls("gh").size).to eq 1
    end

    it "公開か非公開かは短い間だけ覚えて、hook も gh を呼び直さない" do
      sandbox.visibility("PUBLIC")
      sandbox.check("git commit -m x")
      sandbox.check("git commit -m x", session_id: "s2")
      expect(sandbox.calls("gh").size).to eq 1
    end
  end

  requirement "調べられなかったときは、止めずに、調べなかった理由を出す" do
    it "gitleaks が無いと、scan は理由を出して終了コード 2 にする" do
      sandbox.stage("config.rb", "TOKEN = \"#{token}\"\n")
      result = sandbox.scan("staged", without_gitleaks: true)
      expect(result.exit_code).to eq(2), result.output
      expect(result.stderr).to include("gitleaks が入っていない")
    end

    it "gitleaks が失敗すると、scan は理由を出して終了コード 2 にする" do
      sandbox.stage("a.rb", "x = 1\n")
      sandbox.fake_command("gitleaks", exit_code: 2)
      result = sandbox.scan("staged")
      expect(result.exit_code).to eq(2), result.output
      expect(result.stderr).to include("gitleaks が失敗した")
    end

    it "gitleaks が無いとき、hook は止めずに通して、その旨を出す" do
      sandbox.stage("config.rb", "TOKEN = \"#{token}\"\n")
      passed sandbox.check("git commit -m x", without_gitleaks: true), note: "gitleaks が入っていない"
    end

    it "公開か分からないとき、scan は見つけず、理由を出す（終了コード 0）" do
      sandbox.internal_words("#{word}\n")
      sandbox.stage("doc.md", "#{word}\n")
      sandbox.gh_unknown
      result = sandbox.scan("staged")
      expect(result.exit_code).to eq(0), result.output
      expect(result.stderr).to include("公開か分からない")
    end

    it "公開か分からないとき、hook は止めずに通して、その旨を出す" do
      sandbox.internal_words("#{word}\n")
      sandbox.stage("doc.md", "#{word}\n")
      sandbox.gh_unknown
      passed sandbox.check("git commit -m x"), note: "公開か分からない"
    end
  end

  requirement "誤検知で作業を止め続けない" do
    it "同じ指摘は1回目だけ止めて、2回目は通す" do
      sandbox.stage("config.rb", "TOKEN = \"#{token}\"\n")
      denied sandbox.check("git commit -m x")
      passed sandbox.check("git commit -m x")
    end
  end

  requirement "commit にも push にも関係ない操作には、何もしない" do
    it "commit・push 以外のコマンドは何もしない" do
      sandbox.stage("config.rb", "TOKEN = \"#{token}\"\n")
      passed sandbox.check("git status")
      passed sandbox.check("echo 'git commit' > /dev/null")
      passed sandbox.check("ls -la")
    end

    it "引用符の中と heredoc の本文にある git commit は、命令ではないので何もしない" do
      sandbox.stage("config.rb", "TOKEN = \"#{token}\"\n")
      passed sandbox.check(%(echo "run git commit after ok"))
      passed sandbox.check("cat <<'EOF' > memo.md\nnext: git commit -m x\ngit commit -m y\nEOF")
      passed sandbox.check("cat <<-EOF\n\tgit push\n\tEOF\nls")
    end

    it "git のリポジトリの外では、hook は何もしない" do
      passed sandbox.check("git commit -m x", cwd: sandbox.folder("plain"))
    end

    it "git のリポジトリの外では、scan は終了コード 3 にする" do
      expect(sandbox.scan("staged", cwd: sandbox.folder("plain")).exit_code).to eq 3
    end

    it "scan は、使い方を間違えると終了コード 64 にする" do
      expect(sandbox.scan("range").exit_code).to eq 64
      expect(sandbox.scan("staged", "extra").exit_code).to eq 64
      expect(sandbox.scan("bogus").exit_code).to eq 64
    end

    it "hook は --help で使い方を出す" do
      expect(sandbox.help_text).to include("guardrails/confidential")
    end
  end
end
