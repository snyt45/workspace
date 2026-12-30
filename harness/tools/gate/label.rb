require_relative "../lib/hc"
require_relative "failed"

module Gate::Label
  module_function

  def read(terminal)
    return if terminal.empty?
    Hc.json("get", terminal, "--json", err: File::NULL).dig("labels", "gate")
  rescue StandardError
    nil
  end

  def lead(terminal)
    return if terminal.empty?
    Hc.json("get", terminal, "--json", err: File::NULL).dig("labels", "lead")
  rescue StandardError
    nil
  end

  def write(terminal, text)
    return if terminal.empty?
    Hc.call("label", terminal, "gate=#{text}", out: File::NULL, err: File::NULL)
  rescue StandardError
    nil
  end
end
