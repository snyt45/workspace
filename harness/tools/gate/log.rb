require_relative "work"

class Gate::Log
  def initialize(work) = @records = work.records

  def call(commit = nil) = puts(commit ? @records.screens(commit) : @records.rows)
end
