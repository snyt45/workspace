require_relative "failed"
require_relative "../lib/added_comments"

class Gate::Comments
  def initialize(change) = @change = change

  def call
    texts = @change.paths.to_h { [it, [@change.before(it), @change.after(it)]] }
    moved = texts.values.flat_map { |before, after| AddedComments.added_lines(after, before).map(&:last) }.tally
    texts.flat_map do |path, (before, after)|
      added = AddedComments.added(before, after, path).reject { AddedComments.tool_directive?(it) }
      added.reject { moved[it.line].to_i.positive? && (moved[it.line] -= 1) }.map { "#{path}:#{it.number}（#{it.line}）" }
    end
  end
end
