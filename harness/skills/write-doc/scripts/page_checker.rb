require_relative "measured_checks"
require_relative "page"

class PageChecker
  USAGE = <<~TEXT
    page_check.rb - ユーザーが読むページ（Artifact の HTML）を、書いた後に数で調べる。判断はしない
    usage: page_check.rb <page.html>

    最初の文の読点  h1 の直後の段の、最初の文の読点（、）の数
    結論の数字      結論の段の、数字の並びの数。英字に隣り合う数字（4store、ipv4、7ms）は名前の一部として数えない。
                    結論の段は「結論」を含む見出しの下（次の h2 まで）。無ければ h1 の後で最初の、100字以上の段
    本文の字数      h1 より後の本文（段・項目・表・コード・見出し）の字数。空白は数えない
    上限は gold の実測（2026-12-10「返答を照合する仕組み」https://claude.ai/artifact/8zcYY7yjsnXZXQBX174X1c。
    ユーザーの評価「トップレベル」）。gold より悪くしない上限で、よい値の証明ではない。run1 は読点と数字が上限ちょうど。
    ng はユーザーへの知らせで、ページの良し悪しの判定ではない。
    検査ごとに1行「ok／ng 名前 実測 ≤ 上限 ms 見た物」。ng が1つでもあれば exit 1
  TEXT

  LIMITS = { "最初の文の読点" => 1, "結論の数字" => 2, "本文の字数" => 7677 }
  USAGE_LINE = "page_check: usage: page_check.rb <page.html>"

  def initialize(args)
    @args = args
  end

  def call
    return show_usage if ["-h", "--help"].include?(@args.first) && @args.size == 1
    return wrong_usage unless @args.size == 1
    started = MeasuredChecks.clock_ms
    results = measure_all(Page.new(File.read(@args.first, encoding: "UTF-8")))
    MeasuredChecks.report(results, LIMITS, MeasuredChecks.clock_ms - started, time_note: "HTML を読む時間を含め ")
    0
  end

  private

  def show_usage
    puts USAGE
    0
  end

  def wrong_usage
    warn USAGE_LINE
    1
  end

  def measure_all(page)
    {
      "最初の文の読点" => MeasuredChecks.measure { [page.first_sentence.count("、"), page.first_sentence] },
      "結論の数字" => MeasuredChecks.measure { [page.numbers_in_conclusion.size, page.numbers_in_conclusion.join(" ")] },
      "本文の字数" => MeasuredChecks.measure { [page.body_chars, ""] },
    }
  end
end
