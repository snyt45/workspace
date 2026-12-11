#!/opt/homebrew/opt/ruby/bin/ruby

USAGE = <<~TEXT.freeze
  brief_check.rb - ページを書かせる依頼文（Markdown）を、作業者に渡す前に数で調べる。判断はしない
  usage: brief_check.rb <brief.md>

  問いの数          番号付きの行（「1. 」「2. 」…）の数
  見立ての無い問い  番号付きの行のうち、括弧も「例」も無い行の数（何を当てはめるかの手がかりが無い問い）
  品質の指示の欠け  QUALITY の言い回しのうち、依頼文に無い物の数
  上限は gold の依頼文の実測（2026-12-10「返答を照合する仕組み」。ユーザーの評価「トップレベル」）。
  資料を外した依頼文は形に出ないので止められない。問いの的や手がかりの当たり外れは決まらない。
  検査ごとに1行「ok／ng 名前 実測 ≤ 上限 ms 見た物」。ng が1つでもあれば exit 1
TEXT

LIMITS = { "問いの数" => 5, "見立ての無い問い" => 0, "品質の指示の欠け" => 0 }.freeze
QUALITY = ["不要な情報を削ぎ落とし", "用語は初出で一言説明"].freeze

if ARGV == ["-h"] || ARGV == ["--help"]
  puts USAGE
  exit
end
abort "brief_check: usage: brief_check.rb <brief.md>" unless ARGV.size == 1

def measure
  started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  value, seen = yield
  [value, seen, (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000]
end

brief = File.read(ARGV[0], encoding: "UTF-8")
started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
questions = brief.scan(/^[[:space:]]*[[:digit:]]+\.[[:space:]]+(.*)$/).flatten
results = {
  "問いの数" => measure { [questions.size, ""] },
  "見立ての無い問い" => measure do
    bare = questions.reject { |question| question.include?("（") || question.include?("(") || question.include?("例") }
    [bare.size, bare.map { |question| question[0, 30] }.join(" / ")]
  end,
  "品質の指示の欠け" => measure do
    missing = QUALITY.reject { |words| brief.include?(words) }
    [missing.size, missing.join(" / ")]
  end,
}
total = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000

ng = 0
results.each do |name, (value, seen, ms)|
  ok = value <= LIMITS[name]
  ng += 1 unless ok
  why = !seen.empty? && !ok ? "  「#{seen[0, 60]}」" : ""
  puts format("%s  %s  %d ≤ %d  %.2fms%s", ok ? "ok" : "ng", name, value, LIMITS[name], ms, why)
end
puts format("検査 %d / ng %d（%.1fms）", results.size, ng, total)
exit 1 unless ng.zero?
