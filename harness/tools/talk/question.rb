require_relative "choice"
require_relative "confirmation"
require_relative "failed"
require_relative "label"

module Talk
  class Question
    SECTION = "質問"
    HEADING = /\A###(?:[ \t]+(.*))?\z/
    ANSWER = /\A-(?: +(.*))?\z/
    OUTCOME_SEPARATOR = /(?::(?: +|\z)|：)/
    META = { "期限" => "due", "待つ間" => "meanwhile" }
    FIELDS = { "例" => "example", **Choice::REASON_FIELD, "前の決定" => "decided", "根拠" => "evidence", **Confirmation::FIELDS, **META }
    FIELD_LINE = /\A(#{FIELDS.keys.join('|')})[:：](.*)\z/
    UNSURE_LINE = /\A推し[:：][ \t]*未確認[。、]?(.*)\z/
    VAGUE_ANSWERS = %w[ok はい いいえ yes no]
    TITLE_WIDTH = 16
    ANSWER_WIDTH = 12

    def self.broken(line) = "「## #{SECTION}」の#{line.number}行目を直してください: #{line.text}"

    attr_reader :title

    def initialize(heading, lines)
      @heading = heading
      @lines = lines
      @title = Label.plain(heading.text[HEADING, 1])
      @plain_lines = []
      @answers = []
      @outcomes = []
      @fields = {}
      @outcome_lines = []
    end

    def to_h
      check_title
      @confirmation = @lines.any? { it.text[FIELD_LINE, 1] == Confirmation::MARK }
      @lines.each { read(it) }
      @confirmation ? confirmation : choice
    end

    private

    def check_title
      return if !title.empty? && Label.width(title) <= TITLE_WIDTH
      raise Failed, "質問の題は1〜#{TITLE_WIDTH}字にしてください（#{@heading.number}行目: #{title}）"
    end

    def read(line)
      if (field = line.text.match(FIELD_LINE))
        read_field(line, FIELDS[field[1]], field[2].strip)
      elsif (unsure = line.text.match(UNSURE_LINE))
        read_field(line, "unsure", unsure[1].strip, empty: true)
      elsif (answer = line.text.match(ANSWER))
        read_answer(line, answer[1].to_s)
      else
        @plain_lines << line
      end
    end

    def read_field(line, key, value, empty: false)
      raise Failed, Question.broken(line) if (value.empty? && !empty) || @fields[key]
      return @plain_lines << line unless field_of_this_kind?(key)
      @fields[key] = value
    end

    def field_of_this_kind?(key)
      return !Confirmation::CHOICE_ONLY.include?(key) if @confirmation
      !Confirmation::FIELDS.value?(key)
    end

    def read_answer(line, text)
      answer, outcome = text.split(OUTCOME_SEPARATOR, 2)
      answer = Label.plain(answer)
      raise Failed, Question.broken(line) if answer.empty?
      check_answer(line, answer)
      @outcome_lines << line if outcome
      @answers << answer
      @outcomes << outcome&.strip
    end

    def check_answer(line, answer)
      at = "（#{line.number}行目: #{answer}）"
      raise Failed, "答えは#{ANSWER_WIDTH}字までにしてください#{at}" if Label.width(answer) > ANSWER_WIDTH
      raise Failed, "答えは、する事を名指しにしてください。例「push する」#{at}" if VAGUE_ANSWERS.include?(answer.downcase)
      raise Failed, "同じ答えがあります#{at}" if @answers.include?(answer)
    end

    def confirmation
      fields = Confirmation.new(title, fields: @fields, answers: @answers, refused_lines: @plain_lines + @outcome_lines).to_h
      build(**fields)
    end

    def choice
      fields = Choice.new(title, fields: @fields, answers: @answers, outcomes: @outcomes, plain_lines: @plain_lines).to_h
      build(**fields)
    end

    def build(why:, recommended:, example: nil, outcomes: nil, decided: nil, evidence: nil, trouble: nil, change: nil, if_left: nil, caution: nil)
      {
        "text" => title, "why" => why, "answers" => checked_answers,
        "due" => @fields["due"], "meanwhile" => @fields["meanwhile"], "from" => nil,
        "recommended" => recommended, "example" => example, "outcomes" => outcomes, "decided" => decided, "evidence" => evidence,
        "trouble" => trouble, "change" => change, "if_left" => if_left, "caution" => caution,
      }
    end

    def checked_answers
      return @answers if @answers.empty? || (2..3).cover?(@answers.size)
      raise Failed, "答えは2〜3個にするか、書かないでください（#{title}）"
    end
  end
end
