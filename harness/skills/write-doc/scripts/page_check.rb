#!/opt/homebrew/opt/ruby/bin/ruby
require_relative "page_checker"

exit PageChecker.new(ARGV).call
