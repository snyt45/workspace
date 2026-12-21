#!/opt/homebrew/opt/ruby/bin/ruby
require_relative "cli"

exit Evidence::Cli.new(ARGV).call
