require "minitest/autorun"
require_relative "../support/leak_scan_sandbox"

describe "leak-scan" do
  let(:sandbox) { LeakScanSandbox.new }
  let(:token) { LeakScanSandbox::FAKE_TOKEN }
  after { sandbox.cleanup }

  def assert_found(result, says)
    assert_equal 1, result.exit_code, result.output
    assert_includes sandbox.findings(result).map { it["text"] }.join("\n"), says
    refute_includes result.output, token
  end

  describe "staged" do
    it "ステージした鍵を、ファイル・行・種類だけ返して見つけた印（終了コード 1）にする" do
      sandbox.stage("config.rb", "# 設定\nTOKEN = \"#{token}\"\n")

      result = sandbox.scan("staged")

      assert_found result, "config.rb:2（github-pat）"
      assert_equal ["secret"], sandbox.findings(result).map { it["kind"] }
    end

    it "鍵が無ければ何も返さず、終了コード 0 にする" do
      sandbox.stage("a.rb", "x = 1\n")

      result = sandbox.scan("staged")

      assert_equal 0, result.exit_code, result.output
      assert_empty result.stdout
    end
  end

  it "tracked は、ステージしていない追跡ファイルの変更も調べる" do
    sandbox.commit("config.rb", "TOKEN = nil\n")
    sandbox.write("repo/config.rb", "TOKEN = \"#{token}\"\n")

    assert_found sandbox.scan("tracked"), "config.rb:1"
  end

  it "range は、コミットの範囲にある鍵を調べる" do
    sandbox.commit("README.md", "clean\n")
    sandbox.commit("config.rb", "TOKEN = \"#{token}\"\n")

    assert_found sandbox.scan("range", "HEAD~1..HEAD"), "config.rb:1"
    assert_equal 0, sandbox.scan("range", "HEAD..HEAD").exit_code
  end

  it "files は、未追跡のファイルも作業ツリーのまま調べる" do
    sandbox.write("repo/new.rb", "TOKEN = \"#{token}\"\n")

    assert_found sandbox.scan("files", "new.rb"), "new.rb:1"
  end

  it "files は、調べる物が無い・消えたファイルだけなら、何も返さず終了コード 0 にする" do
    assert_equal 0, sandbox.scan("files").exit_code
    assert_equal 0, sandbox.scan("files", "gone.rb").exit_code
  end

  it "gitleaks が無いと、調べなかった理由を出して終了コード 2 にする" do
    sandbox.stage("config.rb", "TOKEN = \"#{token}\"\n")

    result = sandbox.scan("staged", without_gitleaks: true)

    assert_equal 2, result.exit_code, result.output
    assert_includes result.stderr, "gitleaks が入っていない"
  end

  it "gitleaks が失敗すると、調べなかった理由を出して終了コード 2 にする" do
    sandbox.stage("a.rb", "x = 1\n")
    sandbox.fake_command("gitleaks", exit_code: 2)

    result = sandbox.scan("staged")

    assert_equal 2, result.exit_code, result.output
    assert_includes result.stderr, "gitleaks が失敗した"
  end

  describe "社外秘" do
    before do
      sandbox.internal_words("# 社内の語\n#{LeakScanSandbox::INTERNAL_WORD}\n")
      sandbox.stage("doc.md", "概要\n#{LeakScanSandbox::INTERNAL_WORD}の設計\n")
    end

    it "公開リポジトリでは、社内の語を行まで示して見つける" do
      sandbox.visibility("PUBLIC")

      assert_found sandbox.scan("staged"), "doc.md:2"
    end

    it "files でも、公開リポジトリでは社内の語を行まで示して見つける" do
      sandbox.visibility("PUBLIC")

      assert_found sandbox.scan("files", "doc.md"), "doc.md:2"
    end

    it "非公開リポジトリでは見ない" do
      sandbox.visibility("PRIVATE")

      assert_equal 0, sandbox.scan("staged").exit_code
    end

    it "公開か分からないときは見つけず、調べなかった理由を出す（終了コード 0）" do
      sandbox.gh_unknown

      result = sandbox.scan("staged")

      assert_equal 0, result.exit_code, result.output
      assert_includes result.stderr, "公開か分からない"
    end

    it "語の一覧が無ければ gh も呼ばない" do
      sandbox.internal_words("")
      sandbox.visibility("PUBLIC")

      sandbox.scan("staged")

      assert_empty sandbox.calls("gh")
    end

    it "公開か非公開かは短い間だけ覚えて、gh を呼び直さない" do
      sandbox.visibility("PUBLIC")

      2.times { sandbox.scan("staged") }

      assert_equal 1, sandbox.calls("gh").size
    end
  end

  it "git のリポジトリの外では、終了コード 3 にする" do
    assert_equal 3, sandbox.scan("staged", cwd: sandbox.folder("plain")).exit_code
  end

  it "使い方を間違えると、終了コード 64 にする" do
    assert_equal 64, sandbox.scan("range").exit_code
    assert_equal 64, sandbox.scan("staged", "extra").exit_code
    assert_equal 64, sandbox.scan("bogus").exit_code
  end
end
