#!/opt/homebrew/opt/ruby/bin/ruby

USAGE = <<~TEXT
  lint.rb - writing-rules の検査。外に出す日本語の文章（Markdown）から、くり返し指摘されたことを機械で拾う。直さない
  usage: lint.rb [--type <型>] <file.md>...   （- か、ファイル無しで標準入力）

  --type <型>     types/<型>.md の「必ず要る見出し:」が、見出しか太字の行として全部あるかも見る。agenda は「問題」に表があるかも見る
  経緯            会話や制作の経緯を指す言葉（前の案、今の実装、決定済み、〜に変えた など）
  長い文          1 文が 80 字を超える（コード、表、見出し、URL は除く）
  並べすぎ        1 文か 1 マスに「、」が 4 つ以上
  括弧の注記      文末の（〜の調査）（〜時点）のような出どころの注記
  よそを探させる  「付録の〜の印」「〜章の表」のように、読み手に別の場所を探させる言い方
  印と凡例        表のマスに同じ注記がくり返し付く、または「「〜」が付いた〜は」と印を文で説明している
  比喩の言葉      「本丸」「肝」「目玉」「柱」のような比喩のビジネス表現（引用の行は除く）
  硬い言葉        「正本」「帰結」のような、業務文書で常用しない語（引用の行は除く）
  箇条書きの後    箇条書きの直後に空行なしで段落が続く（Markdown がその段落を最後の項目に入れる）
  見つかったら「<file>:<行>: <指摘>」を 1 行ずつ出して exit 1
TEXT

TYPES = File.expand_path("../types", File.dirname(File.realpath(__FILE__)))
PROCESS = %w[
  前の案 前の版 今の実装 現在の実装 決定済み に変えた に変更した に直した
  ご要望 ご指摘 要望に 指摘を受け 前回 先ほど さきほど 引き継いだ 読み直して
  プロトタイプでは このセクションは 整理中
]
METAPHOR = /本丸|目玉|肝(?![心臓要炎])|(?<=の|本)柱/
HARD = {
  "正本" => "元になるデータ、基準になるファイル", "導出" => "計算する、求める", "表出" => "見つかる、表に出る",
  "退行" => "以前動いていた機能が動かなくなる", "帰結" => "結果", "所与" => "決まっている、前提の", "毀損" => "損なう、下げる"
}
QUOTE = /\A[[:space:]]*>/
SOURCE_NOTE = /（[^（）]*(?:調査|時点|確認済み)[^（）]*）/
ELSEWHERE = /(?:付録|[0-9０-９]+ ?章|別紙|後述|前述|上記|下記)[^。]{0,24}(?:印|表|一覧)(?:を付けた|の|に)/
LEGEND = /「[^」]{1,30}」(?:が付いた|の付いた|のある|が付く)/
NOTE_IN_CELL = /（[^（）]{1,20}）/
LIST_ITEM = /\A[[:space:]]*(?:[-*]|[[:digit:]]+\.)[[:space:]]+/
HEADING = /\A[[:space:]]*(#|\*\*|<b>)/
REPEAT = 3
LONG = 80
COMMAS = 4

def main(args)
  return puts(USAGE) if args == ["-h"] || args == ["--help"]

  kind = nil
  if args.first == "--type"
    kind, args = args[1], args.drop(2)
    abort "lint: usage: lint.rb [--type <type>] <file.md>..." unless kind
  end
  bad = false
  (args.empty? ? ["-"] : args).each do |name|
    text = name == "-" ? STDIN.read.force_encoding("UTF-8") : File.read(name, encoding: "UTF-8")
    bad = check(name, text) || bad
    bad = check_type(name, text, kind) || bad if kind
  end
  exit(bad ? 1 : 0)
rescue Errno::ENOENT => e
  abort "lint: #{e.message}"
end

def check(name, text)
  found = []
  notes = Hash.new { |hash, note| hash[note] = [] }
  in_code = false
  lines(text).each.with_index(1) do |raw, n|
    line = raw.sub(/[[:space:]]+\z/, "")
    if lstripped(line).start_with?("```")
      in_code = !in_code
      next
    end
    next if in_code || blank?(line) || lstripped(line).start_with?("#")

    plain = strip_inline(line)
    found.concat(word_findings(plain).map { [n, it] })
    found.concat(wording_findings(plain).map { [n, it] }) unless line.match?(QUOTE)
    if lstripped(plain).start_with?("|")
      plain.scan(NOTE_IN_CELL) { notes[Regexp.last_match(0)] << n }
      found.concat(cell_findings(plain).map { [n, it] })
    else
      found.concat(sentence_findings(plain).map { [n, it] })
    end
  end
  found.concat(list_followed_by_text(text))
  notes.each do |note, at|
    found << [at.first, "表のマスに同じ注記「#{note}」が #{at.size} 回: その注記を列にする"] if at.size >= REPEAT
  end
  found.sort.each { |n, message| puts "#{name}:#{n}: #{message}" }
  !found.empty?
end

def word_findings(plain)
  PROCESS.select { plain.include?(it) }.map { "経緯の言葉「#{it}」: 読み手は経緯を知らない。今の設計として書く" } +
    matches(plain, SOURCE_NOTE).map { "出どころの注記「#{it}」: 要るなら本文の 1 文に、要らないなら消す" } +
    matches(plain, LEGEND).map { "印の説明「#{it}」: 印と凡例をやめ、表の列にする" } +
    matches(plain, ELSEWHERE).map { "よそを探させる「#{it}」: 読み手が要るものは、使う場所に置く" }
end

def wording_findings(plain)
  matches(plain, METAPHOR).uniq.map { "比喩の言葉「#{it}」: 何が大事か、何を変えるかを具体的に書く" } +
    HARD.select { |word, _| plain.include?(word) }.map { |word, plainer| "硬い言葉「#{word}」: 「#{plainer}」のように言い換える" }
end

def cell_findings(plain)
  cells = plain.strip.gsub(/\A\|+|\|+\z/, "").split("|", -1)
  return [] if cells.all? { it.strip.match?(/\A[-: ]*\z/) }

  cells.select { it.count("、") >= COMMAS }.map { "1 マスに「、」が #{it.count('、')} つ: 行を分けるか、短くする" }
end

def sentence_findings(plain)
  plain.sub(LIST_ITEM, "").split(/(?<=[。！？])/).map(&:strip).reject(&:empty?).flat_map do |sentence|
    findings = []
    findings << "長い文（#{sentence.length} 字）: 「#{sentence[0, 24]}…」を 2 文に分ける" if sentence.length > LONG
    findings << "「、」が #{sentence.count('、')} つの文: 表か箇条書きにする" if sentence.count("、") >= COMMAS
    findings
  end
end

def list_followed_by_text(text)
  found = []
  in_code = false
  lines(text).each_cons(2).with_index(2) do |(previous, line), n|
    in_code = !in_code if lstripped(previous).start_with?("```")
    next if in_code || blank?(line) || !previous.match?(LIST_ITEM)
    next if line.match?(LIST_ITEM) || line.start_with?(" ", "\t") || lstripped(line).start_with?("|", "#", "```", "<")

    found << [n, "箇条書きの直後に空行が無い: この行が前の項目に入る。間に空行を入れる"]
  end
  found
end

def check_type(name, text, kind)
  labels = lines(text).select { it.match?(HEADING) }.map { label(it) }
  missing = required_headings(kind).reject { |word| labels.any? { it.include?(word) } }
  missing.each { puts "#{name}: 型 #{kind} の見出し「#{it}」が無い" }
  bad = !missing.empty?
  bad = check_problem_tables(name, text) || bad if kind == "agenda"
  bad
end

def required_headings(kind)
  line = File.readlines(File.join(TYPES, "#{kind}.md"), encoding: "UTF-8").find { it.start_with?("必ず要る見出し:") }
  line ? line.split(":", 2)[1].split(",").map(&:strip).reject(&:empty?) : []
end

def check_problem_tables(name, text)
  all = lines(text)
  problems = all.each_index.select { label(all[it]) == "問題" && all[it].match?(HEADING) }
  without_table = problems.reject do |i|
    all.drop(i + 1).take_while { !it.match?(HEADING) }.any? { it.match?(/\A[[:space:]]*(\||<table)/) }
  end
  without_table.each { puts "#{name}:#{it + 1}: 問題に表が無い: 今の設定か、具体の 1 人で起きることを表にする" }.any?
end

def strip_inline(line)
  line.gsub(/<[^>]+>/, "").gsub(/`[^`]*`/, "X").gsub(/\[([^\]]*)\]\([^)]*\)/, '\1').gsub(%r{https?://[^[:space:]]+}, "URL")
end

def label(line) = line.gsub(%r{[#*<>/b[:space:]]}, "")
def matches(text, pattern) = text.to_enum(:scan, pattern).map { Regexp.last_match(0) }
def lines(text) = text.split(/\r\n|\r|\n/)
def lstripped(line) = line.sub(/\A[[:space:]]+/, "")
def blank?(line) = line.match?(/\A[[:space:]]*\z/)

main(ARGV)
