require "json"
require "open3"
require_relative "../../lib/failure"

module PortlessSwitch
  module Portless
    module_function

    def routes = JSON.parse(run("list", "--json")).fetch("routes")

    def point(name, *destination) = run("alias", name, *destination)

    def remove(name) = run("alias", "--remove", name)

    def run(*args)
      output, status = Open3.capture2("portless", *args)
      raise Failure, "portless #{args.first} failed" unless status.success?
      output
    end
  end
end
