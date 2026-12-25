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

  def checks(paths)
    hits = rules.flat_map { |glob, command| paths.select { Plan.matches?(glob, it) }.map { [command, it] } }
    hits.group_by(&:first).transform_values { |pairs| paths & pairs.map(&:last) }
  end

  def uncovered(paths) = paths - checks(paths).values.flatten

  def merge_steps = steps("merge")
  def cleanup_steps = steps("cleanup")

  private

  def lines = @text.lines.map(&:strip).reject(&:empty?)
  def steps(kind) = lines.filter_map { it[/\A@#{kind}\s+(.+)/, 1] }
end
