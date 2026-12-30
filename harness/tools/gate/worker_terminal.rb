require_relative "label"

class Gate::WorkerTerminal
  def initialize(terminal: ENV["HC_TERMINAL_ID"].to_s)
    @terminal = terminal
  end

  def worker? = !Gate::Label.lead(@terminal).nil?
end
