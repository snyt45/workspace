module Wt
  module Say
    module_function

    def announce(message) = $stderr.puts("wt: #{message}")
  end
end
