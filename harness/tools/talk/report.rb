require_relative "failed"
require_relative "question"
require_relative "work_line"

module Talk
  class Report
    QUESTION = Question::SECTION
    NUMBERED = /\A\d+\.(?: +|\z)/
    # 理由: CommonMark では、後ろにバッククォートがある ``` の行は、コードの開きでなく行内コード
    FENCE = /\A {0,3}(`{3,}(?=[^`]*\z)|~{3,})/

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
      parse_questions(sections.pop.lines.reject { it.text.strip.empty? })
    end

    def parse_questions(lines)
      lines.any? { heading?(it) } ? parse_titled(lines) : parse_single_lines(lines)
    end

    def parse_titled(lines)
      refuse_mixed_forms(lines)
      refuse_fences(lines)
      lines.slice_before { heading?(it) }.each_with_object([]) do |(heading, *body), questions|
        add_question(questions, heading, Question.new(heading, body))
      end
    end

    def refuse_mixed_forms(lines)
      line = heading?(lines.first) ? lines.find { it.text.match?(NUMBERED) } : lines.first
      return unless line
      raise Failed, "「## #{QUESTION}」は、「### 題」の形か1行の質問の形の、どちらかにそろえてください（#{line.number}行目）"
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

    def parse_single_lines(lines)
      texts = []
      meta = Question::META.values.to_h { [it, nil] }
      numbered = lines.any? { it.text.match?(NUMBERED) }
      lines.each do |line|
        label, value = line.text.match(Question::META_LINE)&.captures
        if label
          value = value.strip
          unknown_line(line) if value.empty? || meta[Question::META[label]]
          meta[Question::META[label]] = value
        else
          unknown_line(line) if numbered ? !line.text.match?(NUMBERED) : !texts.empty?
          text = line.text.sub(NUMBERED, "").strip
          unknown_line(line) if text.empty?
          texts << text
        end
      end
      raise Failed, "「## #{QUESTION}」の下に質問の文がありません" if texts.empty?
      texts.map { { "text" => it, **meta, "from" => nil } }
    end

    def unknown_line(line)
      raise Failed, "#{Question.broken(line)}\n" \
                    "書ける行は、質問の文1行か「1. 」の形の行の並び#{Question::META.keys.map { "、「#{it}: 」" }.join}です"
    end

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
