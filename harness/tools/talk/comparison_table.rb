require_relative "../lib/failure"
require_relative "label"

module Talk
  class ComparisonTable
    CELL_BREAK = /(?<!\\)\|/
    SEPARATOR_CELL = /\A:?-+:?\z/
    VAGUE_ANSWERS = %w[ok はい いいえ yes no]
    ANSWER_WIDTH = 12

    attr_reader :answers, :rows

    def initialize(lines)
      @lines = lines
      @answers = []
      @rows = []
      read unless lines.empty?
    end

    private

    def read
      header, separator, *body = @lines
      read_answers(header)
      raise Failure, Question.broken(separator || header) unless separator && cells(separator).all?(SEPARATOR_CELL)
      raise Failure, "比べる表に、比べる点の行がありません（#{header.number}行目）" if body.empty?
      @rows = body.map { row(it) }
    end

    def read_answers(header)
      @answers = cells(header).drop(1).map { Label.plain(it) }
      at = "（#{header.number}行目: #{header.text}）"
      raise Failure, "答えは2〜3個にしてください#{at}" unless (2..3).cover?(@answers.size)
      @answers.each { check_answer(it, at) }
      raise Failure, "同じ答えがあります#{at}" if @answers.uniq.size < @answers.size
    end

    def check_answer(answer, at)
      raise Failure, "答えの名前が空です#{at}" if answer.empty?
      raise Failure, "答えは#{ANSWER_WIDTH}字までにしてください#{at}" if Label.width(answer) > ANSWER_WIDTH
      raise Failure, "答えは、する事を名指しにしてください。例「push する」#{at}" if VAGUE_ANSWERS.include?(answer.downcase)
    end

    def row(line)
      row = cells(line)
      return row if row.size == @answers.size + 1 && row.none?(&:empty?)
      raise Failure, Question.broken(line)
    end

    def cells(line)
      inner = line.text.strip.delete_prefix("|").sub(/#{CELL_BREAK}\z/, "")
      inner.split(CELL_BREAK, -1).map { it.strip.gsub("\\|", "|") }
    end
  end
end
