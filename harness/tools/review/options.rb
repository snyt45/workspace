require "optparse"
require_relative "failed"

module Review
  class Options
    attr_reader :plan, :criteria, :base, :record

    def initialize(args)
      @base = "HEAD"
      OptionParser.new do |o|
        o.on("--plan=FILE") { @plan = it }
        o.on("--criteria=FILE") { @criteria = it }
        o.on("--base=COMMIT") { @base = it }
        o.on("--record=FILE") { @record = it }
      end.parse!(args)
      raise Failed, "usage: review --plan <plan file> --criteria <acceptance-criteria.yml> [--base <commit>] [--record <file>]" unless plan && criteria
    end
  end
end
