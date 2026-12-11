require "minitest/autorun"
require_relative "../../support/doc_check_sandbox"

describe "page_check" do
  let(:sandbox) { DocCheckSandbox.new }
  after { sandbox.cleanup }
  ok_page = "<h1>題</h1><p>答えは、これです。</p><h2>結論</h2><p>答えを1つに決める。</p>"

  it "文は。！？で切り、括弧（）「」の中では切らない" do
    checks = sandbox.page_check("<h1>題</h1><p>A、（B。C）「D。」、E。F、G、H。</p>")

    assert_equal "A、（B。C）「D。」、E。", checks["最初の文の読点"].seen
  end

  it "最初の文は、h1 の直後の段から取る" do
    checks = sandbox.page_check("<p>前置き、日付、など</p><h1>題</h1><p>一つ目、です。二つ目、三つ目、です。</p>")

    assert_equal 1, checks["最初の文の読点"].value
  end

  it "結論の段は「結論」を含む見出しの下で、次の h2 まで" do
    html = "<h1>題</h1><p>導入</p><h2>結論</h2><p>答えは1つ。</p><ul><li>2つ目</li></ul><h2>細部</h2><p>3</p>"

    assert_equal 2, sandbox.page_check(html)["結論の数字"].value
  end

  it "結論の見出しが無ければ、h1 の後で最初の100字以上の段を結論とする" do
    html = "<h1>題</h1><p>短い 1</p><p>結論は#{'あ' * 100}で、数は 3 と 4。</p>"

    assert_equal 2, sandbox.page_check(html)["結論の数字"].value
  end

  it "英字に隣り合う数字は名前の一部として数えない" do
    html = "<h1>題</h1><h2>結論</h2><p>toypo4store と 4store-web と ipv4 を、7ms で見る。</p>"

    assert_equal 0, sandbox.page_check(html)["結論の数字"].value
  end

  it "本文の字数は、style・空白・題名を数えない" do
    html = "<style>p{}</style><h1>題名は数えない</h1><p>あ い\nう</p><table><tr><td>え</td></tr></table>"

    assert_equal 4, sandbox.page_check(html)["本文の字数"].value
  end

  it "短くて素直なページは通り、0 で終わる" do
    assert_empty sandbox.stopped(sandbox.page_check(ok_page))
    assert_equal 0, sandbox.exit_code
  end

  it "最初の文に読点が2つあると止まり、見た文を出して 1 で終わる" do
    checks = sandbox.page_check(ok_page.sub("答えは、これです。", "答えは、たぶん、これです。"))

    assert_equal ["最初の文の読点"], sandbox.stopped(checks)
    assert_equal "答えは、たぶん、これです。", checks["最初の文の読点"].seen
    assert_equal 1, sandbox.exit_code
  end

  it "結論に数字が3つあると止まり、見た数字を出す" do
    checks = sandbox.page_check(ok_page.sub("答えを1つに決める。", "63 行で 157 回、107 個。"))

    assert_equal ["結論の数字"], sandbox.stopped(checks)
    assert_equal "63 157 107", checks["結論の数字"].seen
  end

  it "数字を含む名前だけなら通り、横に数が3つあれば止まる" do
    name_only = ok_page.sub("答えを1つに決める。", "4store を 4store-web から呼ぶ。")

    assert_empty sandbox.stopped(sandbox.page_check(name_only))
    assert_equal ["結論の数字"], sandbox.stopped(sandbox.page_check(name_only.sub("呼ぶ。", "63 行で 157 回、107 個呼ぶ。")))
  end

  it "本文が gold より長いと止まる" do
    assert_equal ["本文の字数"], sandbox.stopped(sandbox.page_check(ok_page + "<p>#{'あ' * 8000}</p>"))
  end

  it "ファイルを渡さないと、使い方を出して 1 で終わる" do
    result = sandbox.run_ruby(File.join(DocCheckSandbox::SCRIPTS, "page_check.rb"))

    assert_equal "page_check: usage: page_check.rb <page.html>\n", result.stderr
    assert_equal 1, result.exit_code
  end

  describe "ユーザーが評価したページ（例のフォルダがあるときだけ）" do
    expect_ng = {
      "gold" => [],
      "run1" => [],
      "no-material" => ["最初の文の読点", "結論の数字"].sort,
      "no-quality" => ["最初の文の読点", "本文の字数"].sort,
      "template" => ["最初の文の読点", "結論の数字"].sort,
      "bloated" => ["結論の数字", "本文の字数"].sort,
    }

    before do
      missing = sandbox.examples_missing_message("pages")
      skip missing if missing
    end

    it "どのページも、決めた検査でだけ止まる（よい2つは止まらない）" do
      expect_ng.each do |name, expected|
        assert_equal expected, sandbox.stopped(sandbox.page_check(sandbox.example("pages", "#{name}.html"))), name
      end
    end

    it "どの検査も、悪いページを1つは止める" do
      checks = sandbox.page_check(sandbox.example("pages", "gold.html"))

      checks.keys.each { |check| assert expect_ng.values.flatten.include?(check), check }
    end

    it "上限は gold の実測" do
      checks = sandbox.page_check(sandbox.example("pages", "gold.html"))

      assert_equal sandbox.limits(checks), sandbox.measured(checks)
    end
  end
end
