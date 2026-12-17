require "minitest/autorun"
require_relative "../support/leak_check_sandbox"

describe "leak_check" do
  include LeakCheckAssertions

  let(:sandbox) { LeakCheckSandbox.new }
  let(:token) { LeakCheckSandbox::FAKE_TOKEN }
  after { sandbox.cleanup }

  describe "git commit" do
    it "ステージした鍵を止め、ファイル・行・種類だけ返す（値は返さない）" do
      sandbox.stage("config.rb", "# 設定\nTOKEN = \"#{token}\"\n")

      out = sandbox.check("git commit -m x")

      assert_denied out, says: "config.rb:2"
      assert_includes reason_of(out), "github-pat"
      refute_includes out.to_json, token
    end

    it "git -C と && でつないだ commit も調べる" do
      sandbox.stage("config.rb", "TOKEN = \"#{token}\"\n")

      assert_denied sandbox.check("git -C #{sandbox.repo} commit -m x", cwd: sandbox.root)
      assert_denied sandbox.check("cd #{sandbox.repo} && git add . && git commit -m x", cwd: sandbox.root, session_id: "s2")
    end

    it "commit -a は、ステージしていない追跡ファイルの変更も調べる" do
      sandbox.commit("config.rb", "TOKEN = nil\n")
      sandbox.write("repo/config.rb", "TOKEN = \"#{token}\"\n")

      assert_denied sandbox.check("git commit -am x"), says: "config.rb:1"
    end

    it "同じ指摘は1回目だけ止めて、2回目は通す" do
      sandbox.stage("config.rb", "TOKEN = \"#{token}\"\n")

      assert_denied sandbox.check("git commit -m x")
      assert_passed sandbox.check("git commit -m x")
    end

    it "鍵が無ければ通す" do
      sandbox.stage("a.rb", "x = 1\n")

      assert_passed sandbox.check("git commit -m x")
    end
  end

  describe "git push" do
    it "上流との差にある鍵を止める" do
      sandbox.with_upstream
      sandbox.commit("config.rb", "TOKEN = \"#{token}\"\n")

      assert_denied sandbox.check("git push"), says: "config.rb:1"
    end

    it "送る物が無ければ通す" do
      sandbox.with_upstream

      assert_passed sandbox.check("git push")
    end

    it "上流が無いときは main との差を見る" do
      sandbox.commit("README.md", "clean\n")
      sandbox.git(sandbox.repo, "switch", "-q", "-c", "topic")
      sandbox.commit("config.rb", "TOKEN = \"#{token}\"\n")

      assert_denied sandbox.check("git push -u origin topic")
    end
  end

  describe "それ以外" do
    it "git commit・push 以外のコマンドは何もしない" do
      sandbox.stage("config.rb", "TOKEN = \"#{token}\"\n")

      assert_passed sandbox.check("git status")
      assert_passed sandbox.check("echo 'git commit' > /dev/null")
      assert_passed sandbox.check("ls -la")
    end

    it "git のリポジトリの外では何もしない" do
      assert_passed sandbox.check("git commit -m x", cwd: sandbox.folder("plain"))
    end
  end

  describe "gitleaks が無いとき" do
    it "止めずに通して、その旨を出す" do
      sandbox.stage("config.rb", "TOKEN = \"#{token}\"\n")

      assert_passed sandbox.check("git commit -m x", without_gitleaks: true), note: "gitleaks が入っていない"
    end
  end

  describe "leak-scan が無いとき" do
    it "止めずに通して、その旨を出す" do
      sandbox.stage("config.rb", "TOKEN = \"#{token}\"\n")
      sandbox.without_leak_scan

      assert_passed sandbox.check("git commit -m x", without_gitleaks: true), note: "leak-scan が入っていない"
    end
  end

  describe "社外秘" do
    before do
      sandbox.internal_words("# 社内の語\n#{LeakCheckSandbox::INTERNAL_WORD}\n")
      sandbox.stage("doc.md", "概要\n#{LeakCheckSandbox::INTERNAL_WORD}の設計\n")
    end

    it "公開リポジトリでは、社内の語を止める（行まで示す）" do
      sandbox.visibility("PUBLIC")

      assert_denied sandbox.check("git commit -m x"), says: "doc.md:2"
    end

    it "非公開リポジトリでは見ない" do
      sandbox.visibility("PRIVATE")

      assert_passed sandbox.check("git commit -m x")
    end

    it "公開か分からないときは止めずに通して、その旨を出す" do
      sandbox.gh_unknown

      assert_passed sandbox.check("git commit -m x"), note: "公開か分からない"
    end

    it "語の一覧が無ければ gh も呼ばず通す" do
      sandbox.internal_words("")
      sandbox.visibility("PUBLIC")

      assert_passed sandbox.check("git commit -m x")
      assert_empty sandbox.calls("gh")
    end

    it "公開か非公開かは短い間だけ覚えて、gh を呼び直さない" do
      sandbox.visibility("PUBLIC")

      sandbox.check("git commit -m x")
      sandbox.check("git commit -m x", session_id: "s2")

      assert_equal 1, sandbox.calls("gh").size
    end
  end

  it "--help で使い方を出す" do
    assert_includes sandbox.help_text, "leak_check"
  end
end
