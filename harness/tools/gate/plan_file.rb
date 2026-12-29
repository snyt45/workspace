require "shellwords"
require_relative "work"

class Gate::PlanFile
  attr_reader :path

  def initialize(path, work) = @path = File.expand_path(path, work.folder)

  def read
    raise Gate::Failed, "no plan file: #{path}" unless File.file?(path)
    plan = Plan.read(File.read(path, encoding: "UTF-8"))
    raise Gate::Failed, "plan has missing or malformed keys: #{plan.missing.join(', ')}" unless plan.valid?
    plan
  end
end
