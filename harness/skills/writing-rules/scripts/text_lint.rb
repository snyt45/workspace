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
    PHRASES = [
      "結論から言うと", "重要なのは", "ポイントは", "以下にまとめます", "次のとおりです",
      "と思ったことはありませんか", "いい質問ですね", "参考になれば幸いです",
      "ぜひ試してみてください", "今後が期待されます", "必要なら調整します"
    ].freeze
    CLOSING_NOTE = /これは[^。]{0,30}を示して(?:います|いる)/
    KEY_SYMBOL = /[⌘⌥⇧⌃]/
    INLINE_CODE = /`([^`]+)`/
    URL = %r{[a-zA-Z][a-zA-Z0-9+.-]*://}
    WILDCARD = /[*?{}\[\]<>]/
    PATH_EXT = /\.(?:md|rb|mjs|js|jsx|ts|tsx|json|ya?ml|txt|sh|html?|css|svg|lock|py|go|rs|sql|erb|png|jpe?g|gif|pdf|toml|csv|tsv)\z/
    QUOTE = /\A[[:space:]]*>/
    SOURCE_NOTE = /（[^（）]*(?:調査|時点|確認済み)[^（）]*）/
    ELSEWHERE = /(?:付録|[0-9０-９]+ ?章|別紙|後述|前述|上記|下記)[^。]{0,24}(?:印|表|一覧)(?:を付けた|の|に)/
    LEGEND = /「[^」]{1,30}」(?:が付いた|の付いた|のある|が付く)/
    NOTE_IN_CELL = /（[^（）]{1,20}）/
    LIST_ITEM = /\A[[:space:]]*(?:[-*]|[[:digit:]]+\.)[[:space:]]+/
    REPEAT = 3
    LONG = 80
    COMMAS = 4

    def initialize(name, text, repo: nil)
      @name = name
      @text = text
      @repo = repo
    end

    def messages = findings.sort.map { |n, message| "#{@name}:#{n}: #{message}" }

    private

    def findings
      found = []
      notes = Hash.new { |hash, note| hash[note] = [] }
      lines = @text.split(/\r\n|\r|\n/)
      code_lines = code_line_flags(lines)
      outside_lines = outside_lines_of(lines, code_lines)
      ["", *lines].each_cons(2).with_index(1) do |(previous, raw), n|
        line = raw.sub(/[[:space:]]+\z/, "")
        next if code_lines[n - 1] || line.empty?
        heading = lstripped(line).start_with?("#")

        found << [n, "箇条書きの直後に空行が無い: この行が前の項目に入る。間に空行を入れる"] if !heading && list_followed_by_text?(previous, raw)
        plain = strip_inline(line)
        found.concat(word_findings(plain).map { [n, it] }) unless heading
        unless line.match?(QUOTE)
          found.concat(wording_findings(plain).map { [n, it] }) unless heading
          outside = outside_lines[n - 1]
          found.concat(phrase_findings(outside).map { [n, it] })
          found.concat(key_findings(outside).map { [n, it] })
        end
        found.concat(path_findings(raw).map { [n, it] })
        next if heading
        if lstripped(plain).start_with?("|")
          plain.scan(NOTE_IN_CELL) { notes[Regexp.last_match(0)] << n }
          found.concat(cell_findings(plain).map { [n, it] })
        else
          found.concat(sentence_findings(plain).map { [n, it] })
        end
      end
      notes.each do |note, at|
        found << [at.first, "表のマスに同じ注記「#{note}」が #{at.size} 回: その注記を列にする"] if at.size >= REPEAT
      end
      found
    end

    def code_line_flags(lines)
      in_code = false
      lines.map do |line|
        if lstripped(line).start_with?("```")
          in_code = !in_code
          true
        else
          in_code
        end
      end
    end

    def outside_lines_of(lines, code_lines)
      texts = lines.each_with_index.map do |line, index|
        code_lines[index] || line.match?(QUOTE) ? nil : strip_inline(line)
      end
      flat = texts.map { it || "" }.join("\n")
      hidden, starts = quote_spans(flat)
      offset = 0
      texts.map do |text|
        length = (text || "").length
        out = text ? (0...length).map { |i| char_outside(flat, hidden, starts, offset + i) }.join : ""
        offset += length + 1
        out
      end
    end

    def quote_spans(flat)
      stack = []
      pairs = []
      flat.each_char.with_index do |ch, index|
        stack << index if ch == "「"
        pairs << [stack.pop, index] if ch == "」" && !stack.empty?
      end
      spans = []
      pairs.sort.each do |open, close|
        spans << [open, close] unless spans.any? { |outer_open, outer_close| outer_open <= open && close <= outer_close }
      end
      hidden = Array.new(flat.length, false)
      starts = {}
      spans.each do |open, close|
        (open..close).each { hidden[it] = true }
        starts[open] = true
      end
      [hidden, starts]
    end

    def char_outside(flat, hidden, starts, index)
      return flat[index] unless hidden[index]
      starts[index] ? "X" : ""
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

    def phrase_findings(outside)
      PHRASES.select { outside.include?(it) }.map { "前置きと締めの決まり文句「#{it}」: 消して、用件から書く" } +
        matches(outside, CLOSING_NOTE).map { "締めの意味づけ「#{it}」: 消す" }
    end

    def key_findings(outside)
      matches(outside, KEY_SYMBOL).uniq.map { "キーの記号「#{it}」: Cmd・Option・Shift・Ctrl と名前で書く" }
    end

    def path_findings(raw)
      return [] unless @repo

      raw.scan(INLINE_CODE).flatten.filter_map do |token|
        next unless path_like?(token)
        path = token.sub(/(?::\d+(?:-\d+)?)+\z/, "")
        next if File.exist?(File.expand_path(path, @repo))
        "開けないパス「#{token}」: リポジトリの場所から開けない"
      end
    end

    def path_like?(token)
      return false if token.match?(/\s/) || token.match?(URL) || token.match?(WILDCARD)
      return false if token.start_with?("-", "~", "$", "@") || token.include?("...")
      token.include?("/") && token.match?(PATH_EXT)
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

    def list_followed_by_text?(previous, line)
      previous.match?(LIST_ITEM) && !line.match?(LIST_ITEM) && !line.start_with?(" ", "\t") && !lstripped(line).start_with?("|", "<")
    end

    def strip_inline(line)
      line.gsub(/<[^>]+>/, "").gsub(/`[^`]*`/, "X").gsub(/\[([^\]]*)\]\([^)]*\)/, '\1').gsub(%r{https?://[^[:space:]]+}, "URL")
    end

    def lstripped(line) = line.sub(/\A[[:space:]]+/, "")
    def matches(text, pattern) = text.to_enum(:scan, pattern).map { Regexp.last_match(0) }
  end
end
