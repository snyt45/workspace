require "open3"
require "tmpdir"
require_relative "text"

module Reply
  class NihongoRules
    SKIPPED_LINE = /\A\s*[>|]/
    LIST_LINE = /\A\s*(?:[-*・]|\d+[.)])\s/
    BOLD = /\*\*[^*\n]+\*\*/
    INLINE_CODE = /`[^`]*`/
    SHORT_REPLY = 300
    COMMA_SENTENCES = 5
    TRIM_COMMAS = File.expand_path("../../../claude/.claude/skills/nihongo/scripts/trim_commas.py", __dir__)
    # 例: 「結論から言うと」「必要なら作り直します」
    FILLER = /結論から(?:言う|いう)と|(?:いい|良い)質問です|参考になれば|お役に立てれば|お気軽に|ご不明な点|必要(?:なら|であれば)[^。、]{0,12}(?:調整|修正|直)(?:し)?(?:ます|ましょう)/
    FILLER_RULE = "前置き・決まり文句・毎回の申し出は書かない（nihongo ALWAYS 5）"
    BOLD_RULE = "雑談・相談・短い返事に、太字を使わない（nihongo ALWAYS 7）"
    COMMA_RULE = "読点は、無いと読み違える所と、長い前置きの後にだけ打つ（nihongo SKILL「読点」）"

    def initialize(reply)
      @reply = reply
    end

    # 例: [["前置き…", ["結論から言うと、動きます。"]]]
    def flags
      [
        [FILLER_RULE, fillers],
        [BOLD_RULE, bolds],
        [COMMA_RULE, removable_commas]
      ].reject { |_rule, found| found.empty? }
    end

    private

    def lines
      @lines ||= Text.new(@reply).lines_outside_code.grep_v(SKIPPED_LINE)
    end

    def fillers = lines.select { FILLER.match?(prose(it)) }.map { Text.trim(it) }

    def prose(line) = line.gsub(INLINE_CODE, "").gsub(Text::QUOTE, "")

    def bolds
      return [] if @reply.length > SHORT_REPLY || lines.any? { LIST_LINE.match?(it) }

      lines.select { BOLD.match?(it.gsub(INLINE_CODE, "")) }.map { Text.trim(it) }
    end

    # 例: 外した（「を」の後）：今日は、資料を、送ります。
    def removable_commas
      return [] unless File.exist?(TRIM_COMMAS)

      sentences = trimmed_sentences
      sentences.size >= COMMA_SENTENCES ? sentences.first(3).map { it.sub(/\A外した（[^）]*）：/, "") } : []
    end

    def trimmed_sentences
      Dir.mktmpdir("nihongo-hook") do |dir|
        input = File.join(dir, "reply.md")
        File.write(input, lines.join("\n"))
        log, status = Open3.capture2("python3", TRIM_COMMAS, input, File.join(dir, "out.md"))
        status.success? ? log.lines(chomp: true).grep(/\A外した/) : []
      end
    end
  end
end
