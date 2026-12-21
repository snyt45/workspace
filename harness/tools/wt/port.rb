require "socket"

module Wt
  module Port
    module_function

    def listening?(port)
      ["127.0.0.1", "::1"].any? do |address|
        TCPSocket.new(address, port).close
        true
      rescue SystemCallError
        false
      end
    end
  end
end
