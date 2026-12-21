require_relative "lines"

module Lint
  class TextLint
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
    REPEAT = 3
    LONG = 80
    COMMAS = 4

    include Lines

    def initialize(name, text)
      @name = name
      @text = text
    end

    def messages = findings.sort.map { |n, message| "#{@name}:#{n}: #{message}" }

    private

    def findings
      found = []
      notes = Hash.new { |hash, note| hash[note] = [] }
      in_code = false
      lines(@text).each.with_index(1) do |raw, n|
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
      found.concat(list_followed_by_text)
      notes.each do |note, at|
        found << [at.first, "表のマスに同じ注記「#{note}」が #{at.size} 回: その注記を列にする"] if at.size >= REPEAT
      end
      found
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

    def list_followed_by_text
      found = []
      in_code = false
      lines(@text).each_cons(2).with_index(2) do |(previous, line), n|
        in_code = !in_code if lstripped(previous).start_with?("```")
        next if in_code || blank?(line) || !previous.match?(LIST_ITEM)
        next if line.match?(LIST_ITEM) || line.start_with?(" ", "\t") || lstripped(line).start_with?("|", "#", "```", "<")

        found << [n, "箇条書きの直後に空行が無い: この行が前の項目に入る。間に空行を入れる"]
      end
      found
    end

    def strip_inline(line)
      line.gsub(/<[^>]+>/, "").gsub(/`[^`]*`/, "X").gsub(/\[([^\]]*)\]\([^)]*\)/, '\1').gsub(%r{https?://[^[:space:]]+}, "URL")
    end

    def matches(text, pattern) = text.to_enum(:scan, pattern).map { Regexp.last_match(0) }
  end
end
