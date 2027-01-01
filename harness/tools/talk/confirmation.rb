require_relative "choice"
require_relative "../lib/failure"
require_relative "label"

module Talk
  class Confirmation
    MARK = "困っている事"
    REQUIRED = { MARK => "trouble", "答えると変わる事" => "change", "放っておくと" => "if_left" }
    FIELDS = { **REQUIRED, "気をつける事" => "caution" }
    CHOICE_ONLY = %w[example decided evidence unsure]

    def initialize(title, fields:, answers:, refused_lines:)
      @title = title
      @fields = fields
      @answers = answers
      @refused_lines = refused_lines
    end

    def to_h
      refuse_line
      refuse_missing
      { why:, recommended: @answers.first, **FIELDS.values.to_h { [it.to_sym, value(it)] } }
    end

    private

    def refuse_line
      line = @refused_lines.min_by(&:number) or return
      raise Failure, "確認の質問には、欄の名前の無い文、答えの後ろの結果、案を選ぶ質問の欄は書けません（#{line.number}行目: #{line.text}）"
    end

    def refuse_missing
      return if missing.empty?
      raise Failure, "確認の質問「#{@title}」に足りない物があります: #{missing.join('、')}"
    end

    def missing
      [
        *REQUIRED.merge(Choice::REASON_FIELD).filter_map { |name, key| "「#{name}:」" unless @fields[key] },
        ("2〜3個の答え（「- 答え」の行）" if @answers.size < 2),
      ].compact
    end

    def why = "#{Choice::REASON}#{value('reason')}"
    def value(key) = (Label.plain(@fields[key]) if @fields[key])
  end
end
