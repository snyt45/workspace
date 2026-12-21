#!/opt/homebrew/opt/ruby/bin/ruby
require_relative "cli"

exit Lint::Cli.new(ARGV).call
