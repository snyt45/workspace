require "optparse"
require_relative "../lib/ask_ai"
require_relative "criteria"
require_relative "failed"
require_relative "reviewer"
require_relative "thinking_off_proxy"

module Review
  class Cli
    SYNOPSIS = "review --plan <plan file> --criteria <acceptance-criteria.yml> [--base <commit>] [--save-result <file>]"

    USAGE = <<~TEXT
      review - read the git changes of this folder as a first-time reviewer and an adversarial reviewer, then judge them against the acceptance criteria
      usage: #{SYNOPSIS}
        calls the two reviews at the same time, then the confirmer, then the judge (which is told, for each finding, whether the confirmer made it required). decides pass or fail itself and prints the answer as short lines on stdout: "pass", or one line for each problem (a missing, failed or unproven item, a finding with no decision, a required finding). a failed item without a required finding in its findings is not counted as failed: it is treated as passed and "指摘の無い不合格を捨てた: <criterion> / <item>" is printed for each dropped item. exits 0 when it passes, 1 when it fails, 2 when it could not run. with --save-result, writes the whole answer as one JSON to that file:
          {"findings": [{id, by, file, line, text}], "items": [{criterion, item, pass, evidence, findings}], "decisions": [{finding, required, reason, scene, trace}]}
        reads only the files listed in the environment variable GATE_FILES (one per line) if it is set. tells the judge the commands listed in GATE_CHECKS (one per line) passed. items are the judge's answer as it is. missing items are not filled in.
        decisions are the confirmer's answer, which traces each finding through the code and quotes the lines (trace: [{file, line, quote}]). a required finding with no quote, or with a quote found neither in its file nor in the diff, is made optional, and the reason says why. findings the confirmer left out are asked again once.
        exits 2 and says why on stderr if an AI call fails, times out, or answers with something that is not JSON, or a file is missing.
      REVIEW_AI                  the command that takes a prompt on stdin and prints the answer (default: the one in tools/lib/ask_ai.rb, asked to answer in the shape each role needs)
      REVIEW_AI_TIMEOUT_SECONDS  seconds before a call is cut off (default #{AskAi::DEFAULT_SECONDS})
    TEXT

    def initialize(args)
      @args = args
    end

    def call
      return show_usage if usage_asked?
      ThinkingOffProxy.with_ai_env(ENV) do |ai_env|
        result = review_changes(ai_env)
        save_result(result)
        report(result)
      end
    rescue Failed, Criteria::Invalid, OptionParser::ParseError, SystemCallError, ArgumentError => e
      warn "review: #{e.message}"
      2
    end

    private

    def usage_asked? = ["-h", "--help"].include?(@args.first)

    def show_usage
      puts(USAGE)
      0
    end

    def review_changes(ai_env)
      Reviewer.new(plan_file: options[:plan], criteria_file: options[:criteria], base: options[:base], gate_files: ENV["GATE_FILES"], gate_checks: ENV["GATE_CHECKS"], ai_env:).call
    end


    def options
      @options ||= { base: "HEAD" }.tap do |found|
        OptionParser.new do |o|
          o.on("--plan=FILE") { found[:plan] = it }
          o.on("--criteria=FILE") { found[:criteria] = it }
          o.on("--base=COMMIT") { found[:base] = it }
          o.on("--save-result=FILE") { found[:save_result] = it }
        end.parse!(@args)
        raise Failed, "usage: #{SYNOPSIS}" unless found[:plan] && found[:criteria]
      end
    end

    def save_result(result)
      File.write(options[:save_result], result.to_json) if options[:save_result]
    end

    def report(result)
      problems = result.problems
      puts(result.notices) unless result.notices.empty?
      puts(problems.empty? ? "pass" : problems)
      problems.empty? ? 0 : 1
    end
  end
end
