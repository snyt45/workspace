require_relative "../lib/code_fence"
require_relative "../lib/failure"
require_relative "evidence"
require_relative "question"
require_relative "work_line"

module Talk
  class Report
    QUESTION = Question::SECTION

    NUMBERED = /\A\d+\.(?: +|\z)/

    Line = Data.define(:number, :text)
    Section = Data.define(:heading, :lines)

    def initialize(markdown, work_names:, allow_existing: false)
      @lines = markdown.lines(chomp: true)
      @work_names = work_names
      @allow_existing = allow_existing
    end

    def to_h
      title = read_title
      work = WorkLine.new(@lines[work_line_index], known: @work_names, allow_existing: @allow_existing).to_h
      sections = split_into_sections
      questions = take_questions(sections)
      { "title" => title, **work, "at" => nil, "body" => body_of(sections), "questions" => questions }
    end

    private

    def read_title
      title = @lines.first.to_s[/\A# (.*)/, 1].to_s.strip
      raise Failure, "題がありません。1行目を「# 題」にしてください" if title.empty?
      title
    end

    def work_line_index
      @work_line_index ||= (1...@lines.size).find { !@lines[it].strip.empty? } || @lines.size
    end

    def split_into_sections
      sections = [Section.new(nil, [])]
      outside = CodeFence.outside(@lines)
      @lines.each.with_index(1).drop(work_line_index + 1).each do |text, number|
        if outside[number - 1] && text.start_with?("## ")
          sections << Section.new(text.delete_prefix("## ").strip, [])
        else
          sections.last.lines << Line.new(number, text)
        end
      end
      sections
    end

    def take_questions(sections)
      index = sections.index { it.heading == QUESTION } or return []
      raise Failure, "「## #{QUESTION}」は最後の見出しにしてください" unless index == sections.size - 1
      parse_questions(sections.pop.lines.reject { it.text.strip.empty? }).tap { |questions| check_evidence(questions) }
    end

    def check_evidence(questions)
      texts = questions.filter_map { |question| question["evidence"] }
      Evidence.check(texts) unless texts.empty?
    end

    def parse_questions(lines)
      refuse_single_line_form(lines)
      refuse_fences(lines)
      blocks = lines.slice_before { heading?(it) }.to_a
      refuse_second(blocks)
      blocks.map { |heading, *body| Question.new(heading, body).to_h }
    end

    def refuse_second(blocks)
      heading = blocks.dig(1, 0) or return
      raise Failure, "「## #{QUESTION}」の下の質問は1つにしてください（#{heading.number}行目: #{heading.text}）"
    end

    def refuse_single_line_form(lines)
      first = lines.first
      line = first && heading?(first) ? lines.find { it.text.match?(NUMBERED) } : first
      return if first && !line
      at = "（#{line.number}行目: #{line.text}）" if line
      raise Failure, "「## #{QUESTION}」の下は、質問ごとに「### 題」の形で書いてください#{at}"
    end

    def refuse_fences(lines)
      fence = lines.find { it.text.match?(CodeFence::MARK) }
      raise Failure, Question.broken(fence) if fence
    end

    def heading?(line) = line.text.match?(Question::HEADING)

    def body_of(sections)
      sections.map do |section|
        heading = "## #{section.heading}" if section.heading
        [heading, *section.lines.map(&:text)].compact.drop_while { it.strip.empty? }.join("\n").rstrip
      end.reject(&:empty?).join("\n\n")
    end
  end
end
