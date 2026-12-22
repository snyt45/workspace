require "optparse"
require "json"
require_relative "../lib/change"
require_relative "../lib/plan"
require_relative "diff_review"

module Review
  class Cli
    SYNOPSIS = "review --plan <plan file> --criteria <acceptance-criteria.yml> [--base <commit>] [--previous <file>] [--save-result <file>]"

    USAGE = <<~TEXT
      review - read the git changes of this folder as a first-time reviewer and an adversarial reviewer, confirm the findings, and decide pass or fail from the required findings
      usage: #{SYNOPSIS}
        calls the two reviews at the same time, then the confirmer (which tells, for each finding, whether it is required). decides pass or fail itself and prints the answer as short lines on stdout: "pass" when no finding is required and every finding has a true or false answer, or one line for each problem (a required finding, a finding with no decision, a finding whose required is not a boolean). exits 0 when it passes, 1 when it fails, 2 when it could not run. with --save-result, writes the whole answer as one JSON to that file:
          {"findings": [{id, by, file, line, text}], "decisions": [{finding, required, reason, scene, trace}], "spendings": [{role, modelUsage, total_cost_usd, duration_ms}]}
        with --previous, reviews again after a fix. the file is the previous round's record: the --save-result JSON of that round plus "plan" (the plan text it read) and "tree" (the git tree of the files in scope). the first and adversarial reviews get only the diff from that tree to now and the plan diff since then. the confirmer is asked whether each required finding of the previous round is fixed; one not answered as fixed stays required. a new finding on a line unchanged since the previous round is made optional. the saved JSON also has "previous": [{finding, file, line, text, fixed, reason}]. with no required finding of the previous round and the same plan text and files in scope, passes without calling the AI.
        spendings has one entry for each call of claude -p, with the tokens each model used. it is left out when the command in REVIEW_AI does not tell them.
        reads only the files listed in the environment variable GATE_FILES (one per line) if it is set.
        decisions are the confirmer's answer, which traces each finding through the code and quotes the lines (trace: [{file, line, quote}]). findings the confirmer left out are asked again once.
        exits 2 and says why on stderr if an AI call fails, times out, answers with something that is not JSON, findings or decisions is not an array of objects, or a file is missing.
      REVIEW_AI                  the command that takes a prompt on stdin and prints the answer (default: the one in tools/lib/ask_ai.rb, asked to answer in the shape each role needs. the confirmer can also use Grep and Glob)
      REVIEW_AI_TIMEOUT_SECONDS  seconds before a call is cut off (default #{AskAi::DEFAULT_SECONDS})
    TEXT

    def initialize(args)
      @args = args
    end

    def call
      return show_usage if usage_asked?
      result = review_changes
      save_result(result)
      report(result)
    rescue AskAi::Error, Repo::Failed, OptionParser::ParseError, JSON::ParserError, KeyError, Psych::Exception, SystemCallError, ArgumentError => e
      warn "review: #{e.message}"
      2
    end

    private

    def usage_asked? = ["-h", "--help"].include?(@args.first)

    def show_usage
      puts(USAGE)
      0
    end

    def review_changes
      repo = Repo.new(Dir.pwd)
      change = Change.new(repo, from: options[:base], tree: repo.tree_now, within: ENV["GATE_FILES"]&.split("\n"))
      previous = JSON.parse(File.read(options[:previous], encoding: "UTF-8")) if options[:previous]
      previous&.fetch("tree")
      DiffReview.new(plan: Plan.read(File.read(options[:plan], encoding: "UTF-8")), change:, previous:, criteria: Criteria.new(options[:criteria])).call
    end

    def options
      @options ||= { base: "HEAD" }.tap do |found|
        OptionParser.new do |o|
          o.on("--plan=FILE") { found[:plan] = it }
          o.on("--criteria=FILE") { found[:criteria] = it }
          o.on("--base=COMMIT") { found[:base] = it }
          o.on("--previous=FILE") { found[:previous] = it }
          o.on("--save-result=FILE") { found[:save_result] = it }
        end.parse!(@args)
        raise ArgumentError, "usage: #{SYNOPSIS}" unless found[:plan] && found[:criteria]
      end
    end

    def save_result(result)
      File.write(options[:save_result], JSON.generate(result.to_h.except("plan"))) if options[:save_result]
    end

    def report(result)
      puts(result.passed? ? "pass" : result.required_lines)
      result.passed? ? 0 : 1
    end
  end
end
