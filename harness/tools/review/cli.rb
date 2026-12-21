require "json"
require_relative "../lib/ask_ai"
require_relative "criteria"
require_relative "diff"
require_relative "failed"
require_relative "options"
require_relative "reviewer"

module Review
  class Cli
    USAGE = <<~TEXT
      review - read the git changes of this folder as a first-time reviewer and an adversarial reviewer, then judge them against the acceptance criteria
      usage: review --plan <plan file> --criteria <acceptance-criteria.yml> [--base <commit>] [--record <file>]
        calls the two reviews at the same time, then the confirmer, then the judge (which is told, for each finding, whether the confirmer made it required). decides pass or fail itself and prints the answer as short lines on stdout: "pass", or one line for each problem (a missing, failed or unproven item, a finding with no decision, a required finding). exits 0 when it passes, 1 when it fails, 2 when it could not run. with --record, writes the whole answer as one JSON to that file:
          {"findings": [{id, by, file, line, text}], "items": [{criterion, item, pass, evidence}], "decisions": [{finding, required, reason, scene, trace}]}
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
      if ["-h", "--help"].include?(@args.first)
        puts(USAGE)
        return 0
      end
      options = Options.new(@args)
      plan = read(options.plan)
      criteria = Criteria.new(read(options.criteria))
      checks = ENV["GATE_CHECKS"].to_s.split("\n").reject(&:empty?)
      diff = Diff.new(options.base, ENV["GATE_FILES"]).text
      verdict = Reviewer.new(plan:, criteria:, diff:, checks:).call
      File.write(options.record, verdict.to_json) if options.record
      problems = verdict.problems
      puts(problems.empty? ? "pass" : problems)
      problems.empty? ? 0 : 1
    rescue Failed, Criteria::Invalid, OptionParser::ParseError => e
      warn "review: #{e.message}"
      2
    end

    private

    def read(file)
      raise Failed, "no such file: #{file}" unless File.file?(file)
      File.read(file, encoding: "UTF-8")
    end
  end
end
