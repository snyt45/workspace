require_relative "progress"

class Gate::EndPlanning
  def call = Gate::Progress.new.clear_planning
end
