require_relative "failed"

module Talk
  class Report
    QUESTION = "質問"
    META = { "期限" => "due", "待つ間" => "meanwhile" }
    NUMBERED = /\A\d+\.(?: +|\z)/
    # 理由: CommonMark では、後ろにバッククォートがある ``` の行は、コードの開きでなく行内コード
    FENCE = /\A {0,3}(`{3,}(?=[^`]*\z)|~{3,})/

    Line = Data.define(:number, :text)
    Section = Data.define(:heading, :lines)

    def initialize(markdown)
      @lines = markdown.lines(chomp: true)
    end

    def to_h
      title = read_title
      sections = split_into_sections
      questions = take_questions(sections)
      { "title" => title, "at" => nil, "image" => nil, "body" => body_of(sections), "questions" => questions }
    end

    private

    def read_title
      title = @lines.first.to_s[/\A# (.*)/, 1].to_s.strip
      raise Failed, "題がありません。1行目を「# 題」にしてください" if title.empty?
      title
    end

    def split_into_sections
      sections = [Section.new(nil, [])]
      fence = nil
      @lines.each.with_index(1).drop(1).each do |text, number|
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
      texts = []
      meta = META.values.to_h { [it, nil] }
      numbered = lines.any? { it.text.match?(NUMBERED) }
      lines.each do |line|
        label, value = line.text.match(/\A(#{META.keys.join('|')})[:：](.*)\z/)&.captures
        if label
          value = value.strip
          unknown_line(line) if value.empty? || meta[META[label]]
          meta[META[label]] = value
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
      raise Failed, "「## #{QUESTION}」の#{line.number}行目を直してください: #{line.text}\n" \
                    "書ける行は、質問の文1行か「1. 」の形の行の並び#{META.keys.map { "、「#{it}: 」" }.join}です"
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
