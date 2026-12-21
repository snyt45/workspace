require "json"
require "open3"
require_relative "failure"

module HcBg
  module Hc
    module_function

    def call(*args)
      output, status = Open3.capture2("hc", *args)
      raise Failure, "hc #{args.first} failed" unless status.success?
      output
    end

    def terminals(*args) = JSON.parse(call(*args)).fetch("terminals")
  end
end
