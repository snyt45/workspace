require_relative "../lib/hc"
require_relative "failed"

module Gate::Label
  module_function

  def read(terminal) = label_of(terminal, "gate")
  def lead(terminal) = label_of(terminal, "lead")

  def write(terminal, text)
    return if terminal.empty?
    Hc.call("label", terminal, "gate=#{text}", out: File::NULL, err: File::NULL)
  rescue StandardError
    nil
  end

  def label_of(terminal, key)
    return if terminal.empty?
    Hc.json("get", terminal, "--json", err: File::NULL).dig("labels", key)
  rescue StandardError
    nil
  end
end

class Gate::WorkerTerminal
  Unreadable = Class.new(StandardError)

  def initialize(terminal: ENV["HC_TERMINAL_ID"].to_s) = @terminal = terminal

  def worker?
    worker!
  rescue Unreadable
    false
  end

  def worker!
    return false if @terminal.empty?

    labels = Hc.json("get", @terminal, "--json", err: File::NULL)["labels"]
    raise Unreadable, "hc get #{@terminal} failed: no labels" unless labels.is_a?(Hash)

    !labels["lead"].nil?
  rescue Unreadable
    raise
  rescue StandardError => e
    raise Unreadable, "hc get #{@terminal} failed: #{e.message}"
  end
end
