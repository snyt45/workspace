#!/opt/homebrew/opt/ruby/bin/ruby
require "json"
require "optparse"
require_relative "../lib/change"
require_relative "../lib/plan"
require_relative "diff_review"

options = {}
begin
  OptionParser.new { |o| %w[plan previous save-result].each { |name| o.on("--#{name}=VALUE") { options[name] = it } } }.parse!
  previous = JSON.parse(File.read(options["previous"], encoding: "UTF-8")) if options["previous"]
  repo = Repo.new(Dir.pwd)
  plan = Plan.read(File.read(options["plan"] || ARGV.first.to_s, encoding: "UTF-8"))
  change = Change.new(repo, from: "HEAD", tree: repo.tree_now, within: ENV["GATE_FILES"]&.split("\n"))
  result = Review::DiffReview.new(plan:, change:, previous:).call
  File.write(options["save-result"], JSON.generate(result.to_h.except("plan"))) if options["save-result"]
rescue AskAi::Error, Repo::Failed, OptionParser::ParseError, JSON::ParserError, KeyError, TypeError, Psych::Exception, SystemCallError, ArgumentError => e
  warn e.message
  exit 2
end
puts(result.passed? ? "pass" : result.required_lines)
exit(result.passed? ? 0 : 1)
