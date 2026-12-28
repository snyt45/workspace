require "cgi/escape"
require "uri"
require_relative "failed"

module Talk
  class Embed
    TYPES = {
      ".png" => "image/png", ".jpg" => "image/jpeg", ".jpeg" => "image/jpeg", ".gif" => "image/gif", ".webp" => "image/webp",
      ".svg" => "image/svg+xml", ".avif" => "image/avif", ".bmp" => "image/bmp", ".ico" => "image/x-icon",
    }
    EMBEDDED = {
      "img" => %w[src srcset], "source" => %w[srcset], "input" => %w[src], "video" => %w[poster], "image" => %w[href xlink:href],
      "feimage" => %w[href xlink:href],
    }
    QUOTED = /"[^"]*"|'[^']*'/
    INSIDE_TAG = /(?:[^>"']|#{QUOTED})*/
    PIECE = %r{<!--.*?(?:-->|\z)|(?<open><(?<raw>script|style)\b#{INSIDE_TAG}>)(?<content>.*?)(?<close></\k<raw>\s*>|\z)|<[a-z]#{INSIDE_TAG}>}mi
    ATTRIBUTE = /(?<name>[^\s"'<>\/=]+)(?<equals>\s*=\s*)(?<value>#{QUOTED}|[^\s"'>]+)/
    CSS = %r{/\*.*?\*/|url\(\s*(?:"(?<double>(?:\\.|[^"\\])*)"|'(?<single>(?:\\.|[^'\\])*)'|(?<bare>[^)"'\s]*))\s*\)}mi

    def initialize(folder)
      @folder = folder
    end

    def call(html)
      html.gsub(PIECE) do |piece|
        match = Regexp.last_match
        next piece if piece.start_with?("<!--")
        next rewrite_tag(piece) unless match[:raw]
        content = match[:raw].casecmp?("style") ? rewrite_css(match[:content]) : match[:content]
        rewrite_tag(match[:open]) + content + match[:close]
      end
    end

    private

    def rewrite_tag(tag)
      element = tag[/\A<([^\s\/>]+)/, 1].downcase
      tag.gsub(ATTRIBUTE) do |attribute|
        match = Regexp.last_match
        written = CGI.unescapeHTML(match[:value].sub(/\A(["'])(.*)\1\z/m, '\2'))
        rewritten = rewrite_value(element, match[:name].downcase, written)
        rewritten == written ? attribute : %(#{match[:name]}#{match[:equals]}"#{CGI.escapeHTML(rewritten)}")
      end
    end

    def rewrite_value(element, name, value)
      return rewrite_css(value) if name == "style"
      return value unless EMBEDDED[element]&.include?(name)
      name == "srcset" ? rewrite_srcset(value) : data_url(value)
    end

    def rewrite_srcset(value)
      value.scan(/[\s,]*(\S*[^\s,])([^,]*)/).map { |url, descriptor| "#{data_url(url)}#{descriptor}".rstrip }.join(", ")
    end

    def rewrite_css(css)
      css.gsub(CSS) do |found|
        match = Regexp.last_match
        url = match[:double] || match[:single] || match[:bare]
        next found unless url
        embedded = data_url(url)
        embedded == url ? found : %(url("#{embedded}"))
      end
    end

    def data_url(url)
      return url if url.strip.match?(%r{\A(?:$|#|//|(?!file:)[a-z][a-z0-9+.-]+:)}i)
      path, anchor = url.strip.split("#", 2)
      file = local_file(path)
      type = TYPES[File.extname(file).downcase] or return url
      raise Failed, "HTML が読む画像がありません: #{url}（#{file}）" unless File.file?(file)
      "data:#{type};base64,#{[File.binread(file)].pack('m0')}#{"##{anchor}" if anchor}"
    end

    def local_file(path)
      path = path.sub(/\?.*/m, "").sub(%r{\Afile://(?:localhost)?}i, "")
      File.absolute_path(URI::RFC2396_PARSER.unescape(path), @folder)
    end
  end
end
