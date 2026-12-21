require "json"
require "open3"
require_relative "failure"

module StartWorker
  module Shell
    module_function

    def capture(*command)
      output, status = Open3.capture2(*command)
      raise Failure, "#{command.first(2).join(' ')} failed" unless status.success?
      output
    end

    def hc_json(*args) = JSON.parse(capture("hc", *args))
  end
end
