require_relative "../lib/hc"
require_relative "screen"
require_relative "work"

class Gate::Progress
  PLANNING = "計画中"

  def initialize(screen = Gate::Screen.new, terminal: ENV["HC_TERMINAL_ID"].to_s)
    @screen = screen
    @terminal = terminal
    @shown = false
  end

  def during(text)
    show(text)
    yield
  ensure
    clear
  end

  def show(text)
    @shown = true
    @screen.progress(text)
    write_label(text)
  end

  def clear
    return unless @shown
    @shown = false
    write_label("")
  end

  def keep_planning
    @screen.progress(PLANNING)
    write_label(PLANNING)
  end

  def clear_planning
    write_label("") if label == PLANNING
  end

  private

  def label
    return if @terminal.empty?
    Hc.json("get", @terminal, "--json", err: File::NULL).dig("labels", "gate")
  rescue StandardError
    nil
  end

  def write_label(text)
    return if @terminal.empty?
    system("hc", "label", @terminal, "gate=#{text}", out: File::NULL, err: File::NULL)
  rescue SystemCallError
    false
  end
end
