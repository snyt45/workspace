module Wt
  Failure = Class.new(StandardError)

  module Say
    module_function

    def announce(message) = $stderr.puts("wt: #{message}")
  end
end
