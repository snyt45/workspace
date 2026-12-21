module Reply
  class Text
    FENCE = "```"
    LINE_BREAK = /\r\n|\n|\r/
    SPACE = /[[:space:]]/
    QUOTE = /「[^」]*」/

    def self.trim(text) = text.sub(/\A#{SPACE}+/, "").sub(/#{SPACE}+\z/, "")

    def self.without_spaces(text) = text.gsub(/#{SPACE}+/, "")

    def initialize(reply)
      @reply = reply
    end

    # 例: "a\n```\nb\n```\nc" → ["a", "c"]（コードの囲みの行と中は返さない）
    def lines_outside_code
      in_code = false
      @reply.split(LINE_BREAK).reject do |line|
        fence = self.class.trim(line).start_with?(FENCE)
        in_code = !in_code if fence
        fence || in_code
      end
    end
  end
end
