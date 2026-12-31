require "cgi/escape"
require_relative "embed"
require_relative "evidence"
require_relative "failed"
require_relative "markdown"
require_relative "place_tables"
require_relative "question_tables"

module Talk
  class Page
    Rendered = Data.define(:html, :source_markdown)

    WIDTH = 1200
    TEXT_WIDTH = 824
    SIDE_PADDING = 24
    TEMPLATE = File.join(__dir__, "page.html")
    # 理由: HTML の閉じ忘れたコメントや要素は後ろを飲み込むので、本文の前で閉じる。開いていなければ、閉じタグは無視される
    CLOSERS = "<!----></style></script></textarea></title></template></xmp></iframe></noscript>"
    STYLE = File.read(File.join(__dir__, "style.css"))
    FONT = STYLE.match(/font:(?<size>\d+px)\S* "(?<name>[^"]+)"/).then { "#{it[:name]} #{it[:size]}" }
    COLORS = STYLE[/:root\{(.*?)\}/, 1].scan(/--[\w-]+/).join(" ")

    def initialize(title:, body:, html_file: nil, questions: [], title_heading: true, place_tables: true)
      @title = title
      @body = body
      @html_file = html_file && File.expand_path(html_file)
      @questions = questions
      @title_heading = title_heading
      @place_tables = place_tables
    end

    def render
      source = read_source
      evidence = evidence_of(@questions)
      excerpts = evidence.map { |items| items&.excerpts }
      requests = excerpts.compact.flatten.compact.map(&:request)
      places = @place_tables ? PlaceTables.new : nil
      rendered = Markdown.render(@body, html: embed(source), source:, evidence: requests, tables: places)
      values = {
        "{{title}}" => CGI.escapeHTML(@title),
        "{{style}}" => STYLE,
        "{{width}}" => (WIDTH + SIDE_PADDING * 2).to_s,
        "{{side}}" => SIDE_PADDING.to_s,
        "{{questions}}" => QuestionTables.new(@questions, evidence: shown_evidence(evidence, excerpts, rendered.evidence)).to_html,
        "{{heading}}" => title_heading,
        "{{text_width}}" => TEXT_WIDTH.to_s,
        "{{html}}" => html_part(rendered.html),
        "{{body}}" => places ? places.to_html(rendered.markdown, rendered.table_evidence) : rendered.markdown,
      }
      Rendered.new(File.read(TEMPLATE).gsub(Regexp.union(values.keys), values), rendered.source)
    end

    private

    def title_heading = @title_heading ? %(<h1 class="talk-title">#{CGI.escapeHTML(@title)}</h1>) : ""

    def read_source
      return "" unless @html_file
      raise Failed, "HTML のファイルがありません: #{@html_file}" unless File.file?(@html_file)
      fragment = File.read(@html_file)
      raise Failed, "HTML のファイルが空です: #{@html_file}" if fragment.strip.empty?
      fragment
    end

    def embed(source)
      return "" unless @html_file
      Embed.new(File.dirname(@html_file)).call(source)
    end

    def html_part(fragment)
      return "" unless @html_file
      %(<div class="talk-html">\n#{fragment}\n#{CLOSERS}</div>\n)
    end

    def evidence_of(questions)
      questions.map { |question| Evidence.new(question["evidence"]) if question["evidence"] }
    end

    def shown_evidence(evidence, excerpts, highlighted)
      queue = highlighted.each
      evidence.each_with_index.map do |items, index|
        Evidence.shown(items.entries, excerpts[index], queue) if items
      end
    end
  end
end
