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

  def rules = lines.reject { it.start_with?("#", "@") }.map { it.split(/\s+/, 2) }.select { it.size == 2 }

  def checks(paths) = rules.filter_map { |glob, command| command if paths.any? { Plan.matches?(glob, it) } }.uniq

  def merge_steps = steps("merge")
  def cleanup_steps = steps("cleanup")

  private

  def lines = @text.lines.map(&:strip).reject(&:empty?)
  def steps(kind) = lines.filter_map { it[/\A@#{kind}\s+(.+)/, 1] }
end
