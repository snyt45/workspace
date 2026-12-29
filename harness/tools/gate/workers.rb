require_relative "../lib/hc"
require_relative "label"

class Gate::Workers
  WORKING = "実装中"

  def initialize(folder, terminal: ENV["HC_TERMINAL_ID"].to_s)
    @worktree = File.basename(folder)
    @terminal = terminal
  end

  def working = write_workers(WORKING)
  def clear = write_workers("")

  private

  def write_workers(text)
    return if @terminal.empty?
    addresses.each { Gate::Label.write(it, text) }
  rescue StandardError
    nil
  end

  def addresses = Hc.json("ls", "--json", "--label", "worktree=#{@worktree}", "--label", "lead=#{lead}", err: File::NULL).fetch("terminals").map { it["address"] }
  def lead = Hc.json("get", @terminal, "--json", err: File::NULL).dig("labels", "lead") || @terminal
end
