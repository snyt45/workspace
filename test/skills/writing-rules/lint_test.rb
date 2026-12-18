require "minitest/autorun"
require_relative "../../support/lint_sandbox"

describe "writing-rules の lint" do
  let(:sandbox) { LintSandbox.new }
  after { sandbox.cleanup }

  it "指摘が無ければ何も出さず 0 で終わる" do
    assert_empty sandbox.lint("# 題\n\n答えは、これです。\n")
    assert_equal 0, sandbox.result.exit_code
  end

  it "経緯の言葉を拾い、1 で終わる" do
    assert_equal [":1: 経緯の言葉「前の案」: 読み手は経緯を知らない。今の設計として書く"], sandbox.lint("前の案ではこうしていた。\n")
    assert_equal 1, sandbox.result.exit_code
  end

  it "80字を超える文を拾う（コード・見出し・URL は除く）" do
    long = "あ" * 81

    assert_equal [":1: 長い文（81 字）: 「#{'あ' * 24}…」を 2 文に分ける"], sandbox.lint("#{long}\n")
    assert_empty sandbox.lint("#{'あ' * 79}。\n")
    assert_empty sandbox.lint("# #{long}\n\n```\n#{long}\n```\n\n見る https://example.com/#{'a' * 90} 。\n")
  end

  it "1文か1マスに「、」が4つ以上あると拾う" do
    assert_equal [":1: 「、」が 4 つの文: 表か箇条書きにする"], sandbox.lint("あ、い、う、え、お。\n")
    assert_equal [":3: 1 マスに「、」が 4 つ: 行を分けるか、短くする"], sandbox.lint("| 列 |\n|---|\n| あ、い、う、え、お |\n")
  end

  it "文末の出どころの注記を拾う" do
    assert_equal [":1: 出どころの注記「（2026-12 の調査）」: 要るなら本文の 1 文に、要らないなら消す"], sandbox.lint("こうなる（2026-12 の調査）。\n")
  end

  it "読み手に別の場所を探させる言い方を拾う" do
    assert_equal [":1: よそを探させる「付録の一覧の」: 読み手が要るものは、使う場所に置く"], sandbox.lint("付録の一覧の表を見る。\n")
  end

  it "印を文で説明しているのと、表のマスに3回以上くり返す注記を拾う" do
    assert_equal [":1: 印の説明「「★」が付いた」: 印と凡例をやめ、表の列にする"], sandbox.lint("「★」が付いた行は特別。\n")
    table = "| 列 |\n|---|\n| a（注） |\n| b（注） |\n| c（注） |\n"
    assert_equal [":3: 表のマスに同じ注記「（注）」が 3 回: その注記を列にする"], sandbox.lint(table)
  end

  it "比喩のビジネス表現を拾う（肝心・電柱のような別の語は除く）" do
    assert_equal [":1: 比喩の言葉「本丸」: 何が大事か、何を変えるかを具体的に書く"], sandbox.lint("ここが本丸です。\n")
    assert_equal [":1: 比喩の言葉「肝」: 何が大事か、何を変えるかを具体的に書く"], sandbox.lint("この設計の肝は順番です。\n")
    assert_equal [":1: 比喩の言葉「柱」: 何が大事か、何を変えるかを具体的に書く"], sandbox.lint("3本柱で進めます。\n")
    assert_empty sandbox.lint("肝心な所は、電柱の位置です。\n")
  end

  it "業務文書で常用しない硬い言葉を、言い換えの例つきで拾う（引用の行は除く）" do
    assert_equal [":1: 硬い言葉「帰結」: 「結果」のように言い換える"], sandbox.lint("これはその帰結です。\n")
    assert_empty sandbox.lint("> 仕様書の正本は、これが本丸です。\n")
  end

  it "箇条書きの直後に空行なしで続く段落を拾う（入れ子と表は除く）" do
    assert_equal [":2: 箇条書きの直後に空行が無い: この行が前の項目に入る。間に空行を入れる"], sandbox.lint("- 項目\n続きの段落\n")
    assert_empty sandbox.lint("- 項目\n  入れ子\n- 次\n| 表 |\n")
  end

  it "--type で、型の必ず要る見出しが無いことを拾う" do
    findings = sandbox.lint("## 背景\n\n**やったこと**\n", type: "pr")

    assert_equal [": 型 pr の見出し「確かめ方」が無い"], findings
    assert_equal 1, sandbox.result.exit_code
  end

  it "--type agenda で、「問題」に表が無いことを拾う" do
    findings = sandbox.lint("## 問題\n\n本文だけ\n## 方針の案\n## 確認したいこと\n", type: "agenda")

    assert_equal [":1: 問題に表が無い: 今の設定か、具体の 1 人で起きることを表にする"], findings
    assert_empty sandbox.lint("## 問題\n\n| 今 |\n|---|\n| 1 |\n## 方針の案\n## 確認したいこと\n", type: "agenda")
  end

  it "ファイルを渡さなければ標準入力を読む" do
    assert_equal [":1: 経緯の言葉「先ほど」: 読み手は経緯を知らない。今の設計として書く"], sandbox.lint_stdin("先ほど決めた。\n")
  end

  it "読めないファイルや型は、道具の名前つきの文で 1 で終わる" do
    result = sandbox.run_ruby(LintSandbox::LINT, "--type", "none", sandbox.write("draft.md", "あ\n"))

    assert_match(/\Alint: .*none\.md/, result.stderr)
    assert_equal 1, result.exit_code
  end
end
