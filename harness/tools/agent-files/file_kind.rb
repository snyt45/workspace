module AgentFiles
  module FileKind
    HTML = %w[.html .htm]
    OPENED_BY_MACOS = HTML + %w[.pdf]
    MARKDOWN = %w[.md .markdown]
    IMAGES = %w[.png .jpg .jpeg .gif .webp .bmp .ico .svg]

    module_function

    def html?(file) = HTML.include?(File.extname(file).downcase)
    def markdown?(file) = MARKDOWN.include?(File.extname(file).downcase)
    def image?(file) = IMAGES.include?(File.extname(file).downcase)

    def title_of(file)
      text = File.read(file).scrub
      title = if markdown?(file) then text[/^# (.+)$/, 1]
              elsif html?(file) then text[%r{<title[^>]*>(.*?)</title>}mi, 1]
              end
      title.to_s.strip.empty? ? File.basename(file) : title.strip.gsub(/\s+/, " ")
    end
  end
end
