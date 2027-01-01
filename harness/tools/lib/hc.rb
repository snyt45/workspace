require "json"
require "open3"

module Hc
  Failed = Class.new(StandardError)

  module_function

  def call(*args, **spawn_options)
    output, status = Open3.capture2("hc", *args, **spawn_options)
    raise Failed, "hc #{args.first} failed" unless status.success?
    output
  end

  def json(*args, **spawn_options) = JSON.parse(call(*args, **spawn_options))

  def screen_tail(terminal, lines: 15)
    call("read", "--lines", lines.to_s, terminal).rstrip
  rescue Failed
    ""
  end
end
