require_relative "../../tools/review/added_comments"
require_relative "../lib/questioned"

module Comment
  class Findings
    Finding = Data.define(:lines, :message)
    Label = Data.define(:name, :question) do
      def prefix = AddedComments::LABEL_PREFIXES.fetch(name)
    end

    BANNED_ADVICE = "If the comment explains a workaround, fix the workaround itself from first principles (delete it if it is not needed) instead of moving the comment into a name. " \
                    "Otherwise delete it, or express it with names and structure. " \
                    "Keep a \"理由: \" comment only for a quirk of an outside tool that your own code cannot fix (a concrete output example is marked \"例: \")."
    LABELS = [
      Label.new("理由",
                "Check that it is a quirk of an outside tool that your own code cannot fix. If it explains your own design, delete it and express it with names and structure. " \
                "If it is such a quirk, delete the line once, then write the same line again (the second time passes)."),
      Label.new("例",
                "Check that it is a concrete example of an output or a value, not an explanation of the processing. If it explains, delete it and express it with names and structure. " \
                "If it is a concrete example, delete the line once, then write the same line again (the second time passes).")
    ].freeze

    def initialize(change)
      @change = change
    end

    def call
      [banned_finding, *labeled_findings].compact
    end

    private

    def banned_finding
      lines = @change.added_comments.select { AddedComments.plain?(it) }.map(&:line)
      return nil if lines.empty?
      Finding.new(lines, "#{@change.path}: comments added:\n#{bullets(lines)}\n#{BANNED_ADVICE}")
    end

    def labeled_findings
      LABELS.map do |label|
        first_time = first_time_lines(label)
        next nil if first_time.empty?
        Finding.new(first_time, "#{@change.path}: \"#{label.name}: \" comments added:\n#{bullets(first_time)}\n#{label.question}")
      end
    end

    def first_time_lines(label)
      labeled = @change.added_comments.select { label.prefix.match?(it.body) }.map(&:line)
      keys = labeled.to_h { ["#{@change.path}\t#{it}", it] }
      Questioned.new("comment", @change.session_id).first_time(keys.keys).map { keys.fetch(it) }
    end

    def bullets(lines) = lines.map { "- #{it}" }.join("\n")
  end
end
