require_relative "failed"

module Talk
  class Question
    SECTION = "質問"
    HEADING = /\A###(?:[ \t]+(.*))?\z/
    ANSWER = /\A-(?: +(.*))?\z/
    META = { "期限" => "due", "待つ間" => "meanwhile" }
    META_LINE = /\A(#{META.keys.join('|')})[:：](.*)\z/
    HALF_WIDTH = /[\x00-\x7F｡-ﾟ]/
    VAGUE_ANSWERS = %w[ok はい いいえ yes no]
    TITLE_WIDTH = 16
    WHY_WIDTH = 60
    ANSWER_WIDTH = 12

    def self.broken(line) = "「## #{SECTION}」の#{line.number}行目を直してください: #{line.text}"

    attr_reader :title

    def initialize(heading, lines)
      @heading = heading
      @lines = lines
      @title = plain(heading.text[HEADING, 1])
      @why_lines = []
      @answers = []
      @meta = META.values.to_h { [it, nil] }
    end

    def to_h
      check_title
      @lines.each { read(it) }
      { "text" => title, "why" => why, "answers" => answers, **@meta, "from" => nil }
    end

    private

    def check_title
      return if !title.empty? && width(title) <= TITLE_WIDTH
      raise Failed, "質問の題は1〜#{TITLE_WIDTH}字にしてください（#{@heading.number}行目: #{title}）"
    end

    def read(line)
      if (meta = line.text.match(META_LINE))
        read_meta(line, META[meta[1]], meta[2].strip)
      elsif (answer = line.text.match(ANSWER))
        read_answer(line, plain(answer[1]))
      else
        @why_lines << line.text.strip
      end
    end

    def read_meta(line, key, value)
      raise Failed, self.class.broken(line) if value.empty? || @meta[key]
      @meta[key] = value
    end

    def read_answer(line, answer)
      raise Failed, self.class.broken(line) if answer.empty?
      at = "（#{line.number}行目: #{answer}）"
      raise Failed, "答えは#{ANSWER_WIDTH}字までにしてください#{at}" if width(answer) > ANSWER_WIDTH
      raise Failed, "答えは、する事を名指しにしてください。例「push する」#{at}" if VAGUE_ANSWERS.include?(answer.downcase)
      raise Failed, "同じ答えがあります#{at}" if @answers.include?(answer)
      @answers << answer
    end

    def why
      text = plain(@why_lines.join)
      return if text.empty?
      return text if width(text) <= WHY_WIDTH
      raise Failed, "質問の材料は#{WHY_WIDTH}字までにしてください（#{title}: 今#{format('%g', width(text))}字）。残りは本文に書いてください"
    end

    def answers
      return @answers if @answers.empty? || (2..3).cover?(@answers.size)
      raise Failed, "答えは2〜3個にするか、書かないでください（#{title}）"
    end

    def plain(text) = text.to_s.delete("`").strip
    def width(text) = text.each_char.sum { it.match?(HALF_WIDTH) ? 0.5 : 1 }
  end
end
