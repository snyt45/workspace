require "cgi/escape"
require_relative "embed"
require_relative "fragment"
require_relative "markdown"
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

    def initialize(title:, body:, html_file: nil, questions: [])
      @title = title
      @body = body
      @html_file = html_file && File.expand_path(html_file)
      @questions = questions
    end

    def render
      source = read_source
      body, fragment, source_markdown = Markdown.render(@body, html: embed(source), source:)
      values = {
        "{{title}}" => CGI.escapeHTML(@title),
        "{{style}}" => STYLE,
        "{{width}}" => (WIDTH + SIDE_PADDING * 2).to_s,
        "{{side}}" => SIDE_PADDING.to_s,
        "{{questions}}" => QuestionTables.new(@questions).to_html,
        "{{text_width}}" => TEXT_WIDTH.to_s,
        "{{html}}" => html_part(fragment),
        "{{body}}" => body,
      }
      Rendered.new(File.read(TEMPLATE).gsub(Regexp.union(values.keys), values), source_markdown)
    end

    private

    def read_source = @html_file ? Fragment.read(@html_file) : ""

    def embed(source)
      return "" unless @html_file
      Embed.new(File.dirname(@html_file)).call(source)
    end

    def html_part(fragment)
      return "" unless @html_file
      %(<div class="talk-html">\n#{fragment}\n#{CLOSERS}</div>\n)
    end
  end
end
