class Gate::Log
  def initialize(context) = @records = context.records

  def call(commit = nil) = commit ? print(@records.screens(commit)) : puts(@records.rows)
end
