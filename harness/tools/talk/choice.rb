require_relative "evidence"
require_relative "failed"
require_relative "label"

module Talk
  class Choice
    REASON = "推す理由: "
    UNSURE = "推し: 未確認。"
    NO_DECISION = "無し"
    REASON_WIDTH = 60

    def initialize(title, fields:, answers:, outcomes:, plain_lines:)
      @title = title
      @fields = fields
      @answers = answers
      @outcomes = outcomes
      @plain_lines = plain_lines
    end

    def to_h
      refuse_plain_line
      refuse_both
      refuse_missing
      refuse_empty_unsure
      check_width
      check_evidence
      { why:, recommended:, example: @fields["example"], outcomes: (@outcomes unless @answers.empty?), decided:, evidence: @fields["evidence"] }
    end

    private

    def unsure = @fields["unsure"]
    def reason = @fields["reason"]

    def refuse_plain_line
      line = @plain_lines.first or return
      raise Failed, "案を選ぶ質問に、欄の名前の無い文は書けません（#{line.number}行目: #{line.text}）。「例:」か本文へ移してください"
    end

    def refuse_both
      return unless reason && unsure
      raise Failed, "「推す理由:」と「推し: 未確認」は、どちらか1つにしてください（#{@title}）"
    end

    def refuse_missing
      return if missing.empty?
      raise Failed, "質問「#{@title}」に足りない物があります: #{missing.join('、')}"
    end

    def missing
      [
        ("「例:」" unless @fields["example"]),
        ("答えごとの結果（「- 答え: 結果」）" if @outcomes.any? { it.to_s.empty? }),
        (missing_reason unless unsure),
        ("「前の決定:」（無ければ「前の決定: 無し」）" unless @fields["decided"]),
        ("「根拠:」" unless unsure || @answers.empty? || @fields["evidence"]),
      ].compact
    end

    def missing_reason
      return "「推し: 未確認。何が分かれば決まるか」（答えの並びが無い質問）" if @answers.empty?
      "「推す理由:」（調べても決まらない時は「推し: 未確認。何が分かれば決まるか」）" unless reason
    end

    def refuse_empty_unsure
      return unless unsure && Label.plain(unsure).empty?
      raise Failed, "「推し: 未確認。」の後に、何が分かれば決まるかを書いてください（#{@title}）"
    end

    def check_width
      size = Label.width(Label.plain(reason || unsure))
      return if size <= REASON_WIDTH
      name = reason ? "推す理由" : "「推し: 未確認。」の後の文"
      raise Failed, "#{name}は#{REASON_WIDTH}字までにしてください（#{@title}: 今#{format('%g', size)}字）"
    end

    def check_evidence
      Evidence.new(@fields["evidence"]).check if @fields["evidence"]
    end

    def why = reason ? "#{REASON}#{Label.plain(reason)}" : "#{UNSURE}#{Label.plain(unsure)}"
    def recommended = (@answers.first if reason)
    def decided = (@fields["decided"] unless @fields["decided"] == NO_DECISION)
  end
end
