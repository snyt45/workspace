require_relative "added_lines"
require_relative "report"
require_relative "repository_visibility"

module Confidential
  class InternalWords
    ALLOW_MARK = "confidential:allow".freeze
    WORDS_FILE = ENV.fetch("CONFIDENTIAL_WORDS") { File.join(__dir__, "internal-words") }
    VISIBILITY_FIX = "Make `gh repo view --json visibility` succeed (fix `gh auth login` or use a GitHub remote), then push again."

    def initialize(mode, targets, root, report)
      @mode = mode
      @targets = targets
      @root = root
      @report = report
    end

    def call
      return if patterns.empty?

      visibility = RepositoryVisibility.new(@root).call
      return @report.not_checked("cannot tell whether the repository is public, so internal words were not checked", VISIBILITY_FIX) if visibility.nil?
      return unless visibility == "PUBLIC"

      lines = AddedLines.new(@mode, @targets, @root, @report).call.reject { it.text.include?(ALLOW_MARK) }
      patterns.each { |pattern| lines.each { @report.found(finding_of(pattern, it)) if pattern.match?(it.text) } }
    end

    private

    def patterns
      @patterns ||= words.map { Regexp.new(it) }
    end

    def words
      return [] unless File.file?(WORDS_FILE)

      File.readlines(WORDS_FILE, chomp: true, encoding: "UTF-8").map(&:strip).reject { it.empty? || it.start_with?("#") }
    end

    def finding_of(pattern, line)
      Report::Finding.new("word", "word\t#{line.file}\t#{line.number}\t#{pattern.source}", "#{line.file}:#{line.number} (internal word /#{pattern.source}/)")
    end
  end
end
