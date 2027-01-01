require_relative "comparison_table"
require_relative "../lib/failure"
require_relative "label"

module Talk
  class Question
    SECTION = "質問"
    HEADING = /\A###(?:[ \t]+(.*))?\z/
    REQUIRED = { "目的" => "purpose", "決める事" => "ask", "おすすめ" => "recommendation", "返事が無い間" => "meanwhile" }
    FIELDS = { **REQUIRED, "根拠" => "evidence" }
    FIELD_LINE = /\A(#{FIELDS.keys.join('|')})[:：](.*)\z/
    RECOMMENDATION = "おすすめ: "
    UNSURE = /\A未確認(?:[。、]|\z)/
    TITLE_WIDTH = 16
    REASON_WIDTH = 60

    def self.broken(line) = "「## #{SECTION}」の#{line.number}行目を直してください: #{line.text}"

    attr_reader :title

    def initialize(heading, lines)
      @heading = heading
      @lines = lines
      @title = Label.plain(heading.text[HEADING, 1])
      @table_lines = []
      @fields = {}
    end

    def to_h
      check_title
      @lines.each { read(it) }
      refuse_missing
      check_recommendation
      check_meanwhile
      build(ComparisonTable.new(@table_lines))
    end

    private

    def check_title
      return if !title.empty? && Label.width(title) <= TITLE_WIDTH
      raise Failure, "質問の題は1〜#{TITLE_WIDTH}字にしてください（#{@heading.number}行目: #{title}）"
    end

    def read(line)
      if (field = line.text.match(FIELD_LINE))
        read_field(line, FIELDS[field[1]], field[2].strip)
      elsif line.text.start_with?("|")
        @table_lines << line
      else
        raise Failure, "質問に、項目の名前の無い文は書けません（#{line.number}行目: #{line.text}）。比べる表の行か本文に書いてください"
      end
    end

    def read_field(line, key, value)
      raise Failure, Question.broken(line) if value.empty? || @fields[key]
      @fields[key] = value
    end

    def refuse_missing
      missing = REQUIRED.filter_map { |name, key| "「#{name}:」" unless @fields[key] }
      missing << "比べる表（表の無い質問は「おすすめ: 未確認。」だけ）" if @table_lines.empty? && @fields["recommendation"] && !unsure?
      return if missing.empty?
      raise Failure, "質問「#{title}」に足りない物があります: #{missing.join('、')}"
    end

    def recommendation = Label.plain(@fields["recommendation"])
    def unsure? = recommendation.match?(UNSURE)

    def check_recommendation
      reason = recommendation.sub(UNSURE, "").strip
      raise Failure, "「おすすめ: 未確認。」の後に、何が分かれば決まるかを書いてください（#{title}）" if reason.empty?
      size = Label.width(reason)
      return if size <= REASON_WIDTH
      raise Failure, "おすすめの理由は#{REASON_WIDTH}字までにしてください（#{title}: 今#{format('%g', size)}字）"
    end

    def check_meanwhile
      return unless @fields["meanwhile"].start_with?("未確認")
      raise Failure, "「返事が無い間:」には、進める事か、止まる事を書いてください（#{title}）"
    end

    def build(table)
      {
        "text" => title, "why" => "#{RECOMMENDATION}#{recommendation}", "answers" => table.answers,
        "recommended" => (table.answers.first unless unsure?), "meanwhile" => @fields["meanwhile"],
        "purpose" => @fields["purpose"], "ask" => @fields["ask"], "rows" => table.rows, "evidence" => @fields["evidence"],
      }
    end
  end
end
