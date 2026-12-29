require "open3"
require_relative "failed"

module Talk
  class Evidence
    LINE_NUMBERS = /:\d+(?:-\d+)?\z/
    COMMIT_WORD = /\Aコミット[ \t]*/
    COMMIT = /\A\h{7,40}\z/

    def initialize(text)
      @places = text.split("、").map { place(it) }.reject(&:empty?)
    end

    def check
      return if @places.any? { file?(it) || commit?(it) }
      raise Failed, "根拠のファイルもコミットも見つかりません: #{@places.join('、')}\n" \
                    "根拠は、絶対パスか ~/ で始まるパスでも書けます。コミットは、今いるフォルダのリポジトリで探します"
    end

    private

    def place(text) = text.delete("`").strip.sub(COMMIT_WORD, "").sub(LINE_NUMBERS, "")

    def file?(place)
      return File.file?(File.expand_path(place)) if place.start_with?("~/")
      File.file?(File.absolute_path(place)) || (!top.empty? && File.file?(File.absolute_path(place, top)))
    end

    def commit?(place) = place.match?(COMMIT) && !git("rev-parse", "--verify", "--quiet", "#{place}^{commit}").empty?

    def top = @top ||= git("rev-parse", "--show-toplevel")

    def git(*args)
      out, _, status = Open3.capture3("git", *args)
      status.success? ? out.chomp : ""
    end
  end
end
