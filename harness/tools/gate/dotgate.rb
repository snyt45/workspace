require_relative "../lib/plan"
require_relative "failed"

class Gate::Dotgate
  NAME = ".gate"

  attr_reader :text

  def self.in?(dir) = File.exist?(File.join(dir, NAME))

  def initialize(dir)
    file = File.join(dir, NAME)
    @text = File.file?(file) ? File.read(file, encoding: "UTF-8") : ""
  end

  def checks(paths)
    lines.reject { it.start_with?("#", "@") }.filter_map do |line|
      glob, command = line.split(/\s+/, 2)
      command if command && paths.any? { Plan.matches?(glob, it) }
    end.uniq
  end

  def merge_steps = steps("merge")
  def cleanup_steps = steps("cleanup")

  private

  def lines = @text.lines.map(&:strip).reject(&:empty?)
  def steps(kind) = lines.filter_map { it[/\A@#{kind}\s+(.+)/, 1] }
end
