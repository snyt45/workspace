require "open3"
require_relative "failed"

module Talk
  class Evidence
    LINE_NUMBERS = /:(\d+)(?:-(\d+))?\z/
    COMMIT_WORD = /\Aコミット[ \t]+/
    COMMIT = /\A\h{7,40}\z/
    SEPARATOR = "、"

    Entry = Data.define(:written, :place, :lines, :note, :commit) do
      def line_text = lines && (lines.begin == lines.end ? lines.begin.to_s : "#{lines.begin}-#{lines.end}")
      def place_with_lines = lines ? "#{place}:#{line_text}" : place
      def shown_place = commit? ? "コミット #{place}" : place_with_lines
      def commit? = commit
    end

    Excerpt = Data.define(:entry, :path, :lines, :first_line, :last_line) do
      def code = lines.join("\n")

      def language
        extension = File.extname(path).delete_prefix(".").downcase
        extension unless extension.empty?
      end

      def request = { "code" => code, "name" => language }
    end

    Shown = Data.define(:entry, :excerpt, :highlighted)

    class << self
      def check(texts)
        groups = texts.map { |text| new(text).entries }
        raise Failed, missing_message([]) if groups.any?(&:empty?)
        verify(groups.flatten)
      end

      def check_table(entries)
        verify(entries, kind: :table)
      end

      def check_code(texts)
        groups = texts.map { |text| new(text).entries }
        raise Failed, "class が code の details にファイルの場所がありません" if groups.any?(&:empty?)
        entries = groups.flatten
        without_lines = entries.select { |entry| entry.lines.nil? }
        unless without_lines.empty?
          places = without_lines.map(&:place).join(SEPARATOR)
          raise Failed, "コードの場所に行の番号がありません: #{places}\nファイルの場所の後ろに :12 や :12-30 のように行の番号を書いてください"
        end
        verify(entries, kind: :code)
        groups
      end

      def shown(entries, excerpts, highlights)
        entries.zip(excerpts).map do |entry, excerpt|
          Shown.new(entry:, excerpt:, highlighted: excerpt && highlights.next)
        end
      end

      def excerpt(entry)
        return unless entry.lines
        path = file_path(entry.place)
        raise Failed, missing_message([entry]) unless path
        file_lines = read_lines(path)
        first_line = [entry.lines.begin - 3, 1].max
        last_line = [entry.lines.end + 3, file_lines.size].min
        lines = file_lines[(first_line - 1)..(last_line - 1)]
        Excerpt.new(entry:, path:, lines:, first_line:, last_line:)
      end

      def file_path(place)
        if place.start_with?("~/")
          expanded = File.expand_path(place)
          return expanded if File.file?(expanded)
          return
        end
        direct = File.absolute_path(place)
        return direct if File.file?(direct)
        return if top.empty?
        from_top = File.absolute_path(place, top)
        from_top if File.file?(from_top)
      end

      def read_lines(path)
        File.readlines(path, chomp: true, encoding: "UTF-8").map(&:scrub)
      rescue SystemCallError => e
        raise Failed, "根拠のファイルを読めません: #{path}（#{e.message.lines.first.to_s.strip}）"
      end

      def missing_message(missing, kind: :evidence)
        places = missing.map { |entry| kind == :code ? entry.shown_place : entry.place }.join(SEPARATOR)
        if kind == :evidence
          "根拠のファイルかコミットが見つかりません: #{places}\n" \
            "根拠は、絶対パスか ~/ で始まるパスでも書けます。コミットは、今いるフォルダのリポジトリで探します"
        else
          name = kind == :table ? "本文の表の場所" : "コードの場所"
          "#{name}のファイルが見つかりません: #{places}\n" \
          "場所は、今いるフォルダ、そのリポジトリの一番上、絶対パス、~/ で探します。別の作業場所のファイルは、絶対パスか ~/ で書いてください"
        end
      end

      private

      def verify(entries, kind: :evidence)
        missing = entries.reject { |entry| found?(entry) }
        raise Failed, missing_message(missing, kind:) unless missing.empty?
        invalid = entries.select { |entry| invalid_lines?(entry) }
        raise Failed, invalid_message(invalid, kind:) unless invalid.empty?
        too_long = entries.filter_map { |entry| too_long_place(entry) }
        raise Failed, too_long_message(too_long, kind:) unless too_long.empty?
      end

      def found?(entry)
        return commit?(entry.place) if entry.commit?
        !file_path(entry.place).nil? || (!entry.lines && commit?(entry.place))
      end

      def invalid_lines?(entry)
        entry.lines && (entry.lines.begin < 1 || entry.lines.end < entry.lines.begin)
      end

      def too_long_place(entry)
        return unless entry.lines
        path = file_path(entry.place) or raise Failed, missing_message([entry])
        count = read_lines(path).size
        "#{entry.place_with_lines}（#{count}行）" if [entry.lines.begin, entry.lines.end].max > count
      end

      def commit?(place) = place.match?(COMMIT) && !git("rev-parse", "--verify", "--quiet", "#{place}^{commit}").empty?

      def top = @top ||= git("rev-parse", "--show-toplevel")

      def git(*args)
        out, _, status = Open3.capture3("git", *args)
        status.success? ? out.chomp : ""
      end

      def invalid_message(places, kind: :evidence)
        lead = { evidence: "根拠の行の番号は", table: "本文の表の行の番号は", code: "コードの場所の行の番号は" }.fetch(kind)
        "#{lead}、1から始めて、小さい順に書いてください: #{places.map(&:place_with_lines).join(SEPARATOR)}"
      end

      def too_long_message(places, kind: :evidence)
        lead = { evidence: "根拠の行の番号が", table: "本文の表の行の番号が", code: "コードの場所の行の番号が" }.fetch(kind)
        "#{lead}、ファイルの行の数を超えています: #{places.join(SEPARATOR)}"
      end
    end

    def initialize(text)
      @text = text
    end

    def entries
      @entries ||= split_items(@text).filter_map { |item| parse(item) }
    end

    def excerpts
      entries.map { |entry| self.class.excerpt(entry) }
    end

    private

    def split_items(text)
      items = []
      current = +""
      depth = 0
      text.each_char do |char|
        depth += 1 if char == "（"
        depth -= 1 if char == "）" && depth.positive?
        if char == SEPARATOR && depth.zero?
          items << current
          current = +""
        else
          current << char
        end
      end
      items.push(current).map(&:strip).reject(&:empty?)
    end

    def parse(item)
      written = item.strip
      body, note = split_note(written.delete("`"))
      place_text = body.strip
      if place_text.match?(COMMIT_WORD)
        place = place_text.sub(COMMIT_WORD, "").strip
        return Entry.new(written:, place:, lines: nil, note:, commit: true)
      end
      lines = nil
      place = place_text
      if (match = place_text.match(LINE_NUMBERS))
        lines = match[1].to_i..(match[2] || match[1]).to_i
        place = place_text.sub(LINE_NUMBERS, "").strip
      end
      place = written if place.empty?
      Entry.new(written:, place:, lines:, note:, commit: false)
    end

    def split_note(text)
      return [text, nil] unless text.end_with?("）")
      depth = 0
      index = text.length - 1
      while index >= 0
        case text[index]
        when "）" then depth += 1
        when "（"
          depth -= 1
          if depth.zero?
            note = text[(index + 1)...(text.length - 1)].strip
            return [text[0...index], note.empty? ? nil : note]
          end
        end
        index -= 1
      end
      [text, nil]
    end
  end
end
