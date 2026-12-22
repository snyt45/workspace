#!/opt/homebrew/opt/ruby/bin/ruby
require "json"
require "optparse"
require_relative "../lib/change"
require_relative "diff_review"
require_relative "plan_review"

options = {}
begin
  OptionParser.new { |o| %w[plan criteria previous save-result].each { |name| o.on("--#{name}=VALUE") { options[name] = it } } }.parse!
  previous = JSON.parse(File.read(options["previous"], encoding: "UTF-8")) if options["previous"]
  previous&.fetch("plan")
  repo = options["criteria"] ? Repo.new(Dir.pwd) : Repo.at(Dir.pwd)
  plan = Plan.read(File.read(options["plan"] || ARGV.first.to_s, encoding: "UTF-8"))
  review = if options["criteria"]
             previous&.fetch("tree")
             change = Change.new(repo, from: "HEAD", tree: repo.tree_now, within: ENV["GATE_FILES"]&.split("\n"))
             Review::DiffReview.new(plan:, change:, previous:, criteria: Review::Criteria.new(options["criteria"]))
           else
             Review::PlanReview.new(plan:, repo:, previous:)
           end
  result = review.call
  File.write(options["save-result"], JSON.generate(result.to_h.except("plan"))) if options["save-result"]
rescue AskAi::Error, Repo::Failed, OptionParser::ParseError, JSON::ParserError, KeyError, TypeError, Psych::Exception, SystemCallError, ArgumentError => e
  warn e.message
  exit 2
end
puts(result.passed? ? "pass" : result.required_lines)
exit(result.passed? ? 0 : 1)
