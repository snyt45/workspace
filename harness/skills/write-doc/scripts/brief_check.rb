#!/opt/homebrew/opt/ruby/bin/ruby
require_relative "measured_checks"

include MeasuredChecks

USAGE = <<~TEXT
  brief_check.rb - ページを書かせる依頼文（Markdown）を、作業者に渡す前に数で調べる。判断はしない
  usage: brief_check.rb <brief.md>

  問いの数          番号付きの行（「1. 」「2. 」…）の数
  見立ての無い問い  番号付きの行のうち、括弧も「例」も無い行の数（何を当てはめるかの手がかりが無い問い）
  品質の指示の欠け  QUALITY の言い回しのうち、依頼文に無い物の数
  上限は gold の依頼文の実測（2026-12-10「返答を照合する仕組み」。ユーザーの評価「トップレベル」）。
  資料を外した依頼文は形に出ないので止められない。問いの的や手がかりの当たり外れは決まらない。
  検査ごとに1行「ok／ng 名前 実測 ≤ 上限 ms 見た物」。ng が1つでもあれば exit 1
TEXT

LIMITS = { "問いの数" => 5, "見立ての無い問い" => 0, "品質の指示の欠け" => 0 }
QUALITY = ["不要な情報を削ぎ落とし", "用語は初出で一言説明"]

if ARGV == ["-h"] || ARGV == ["--help"]
  puts USAGE
  exit
end
abort "brief_check: usage: brief_check.rb <brief.md>" unless ARGV.size == 1

brief = File.read(ARGV[0], encoding: "UTF-8")
started = clock_ms
questions = brief.scan(/^[[:space:]]*[[:digit:]]+\.[[:space:]]+(.*)$/).flatten
results = {
  "問いの数" => measure { [questions.size, ""] },
  "見立ての無い問い" => measure do
    bare = questions.reject { it.include?("（") || it.include?("(") || it.include?("例") }
    [bare.size, bare.map { it[0, 30] }.join(" / ")]
  end,
  "品質の指示の欠け" => measure do
    missing = QUALITY.reject { brief.include?(it) }
    [missing.size, missing.join(" / ")]
  end,
}
report(results, LIMITS, clock_ms - started)
