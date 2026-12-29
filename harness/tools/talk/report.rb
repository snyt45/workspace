require_relative "failed"
require_relative "evidence"
require_relative "question"
require_relative "work_line"

module Talk
  class Report
    QUESTION = Question::SECTION
    # 理由: CommonMark では、後ろにバッククォートがある ``` の行は、コードの開きでなく行内コード
    FENCE = /\A {0,3}(`{3,}(?=[^`]*\z)|~{3,})/

    NUMBERED = /\A\d+\.(?: +|\z)/

    Line = Data.define(:number, :text)
    Section = Data.define(:heading, :lines)

    def initialize(markdown, work_names:)
      @lines = markdown.lines(chomp: true)
      @work_names = work_names
    end

    def to_h
      title = read_title
      work = WorkLine.new(@lines[work_line_index], known: @work_names).to_h
      sections = split_into_sections
      questions = take_questions(sections)
      { "title" => title, **work, "at" => nil, "body" => body_of(sections), "questions" => questions }
    end

    private

    def read_title
      title = @lines.first.to_s[/\A# (.*)/, 1].to_s.strip
      raise Failed, "題がありません。1行目を「# 題」にしてください" if title.empty?
      title
    end

    def work_line_index
      @work_line_index ||= (1...@lines.size).find { !@lines[it].strip.empty? } || @lines.size
    end

    def split_into_sections
      sections = [Section.new(nil, [])]
      fence = nil
      @lines.each.with_index(1).drop(work_line_index + 1).each do |text, number|
        mark = text[FENCE, 1]
        if !fence && !mark && text.start_with?("## ")
          sections << Section.new(text.delete_prefix("## ").strip, [])
        else
          sections.last.lines << Line.new(number, text)
        end
        if fence
          fence = nil if mark&.start_with?(fence) && text.strip == mark
        else
          fence = mark
        end
      end
      sections
    end

    def take_questions(sections)
      index = sections.index { it.heading == QUESTION } or return []
      raise Failed, "「## #{QUESTION}」は最後の見出しにしてください" unless index == sections.size - 1
      parse_questions(sections.pop.lines.reject { it.text.strip.empty? }).tap { |questions| check_evidence(questions) }
    end

    def check_evidence(questions)
      texts = questions.filter_map { |question| question["evidence"] }
      Evidence.check(texts) unless texts.empty?
    end

    def parse_questions(lines)
      refuse_single_line_form(lines)
      refuse_fences(lines)
      lines.slice_before { heading?(it) }.each_with_object([]) do |(heading, *body), questions|
        add_question(questions, heading, Question.new(heading, body))
      end
    end

    def refuse_single_line_form(lines)
      first = lines.first
      line = first && heading?(first) ? lines.find { it.text.match?(NUMBERED) } : first
      return if first && !line
      at = "（#{line.number}行目: #{line.text}）" if line
      raise Failed, "「## #{QUESTION}」の下は、質問ごとに「### 題」の形で書いてください#{at}"
    end

    def refuse_fences(lines)
      fence = lines.find { it.text.match?(FENCE) }
      raise Failed, Question.broken(fence) if fence
    end

    def add_question(questions, heading, question)
      hash = question.to_h
      if questions.any? { it["text"] == question.title }
        raise Failed, "同じ題の質問があります（#{heading.number}行目: #{question.title}）"
      end
      questions << hash
    end

    def heading?(line) = line.text.match?(Question::HEADING)

    def body_of(sections)
      sections.map do |section|
        heading = "## #{section.heading}" if section.heading
        trim_blank_lines([heading, *section.lines.map(&:text)].compact)
      end.reject(&:empty?).join("\n\n")
    end

    def trim_blank_lines(texts)
      texts.drop_while { it.strip.empty? }.join("\n").rstrip
    end
  end
end
