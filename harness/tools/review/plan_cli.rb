require "optparse"
require_relative "../lib/ask_ai"
require_relative "../lib/ai_answers"
require_relative "failed"
require_relative "plan_files"
require_relative "plan_review_result"
require_relative "plan_round"
require_relative "thinking_off_proxy"

module Review
  class PlanCli
    USAGE = <<~TEXT
      review-plan - read a plan before anything is built, and point out what would go wrong if it were built as written
      usage: review-plan <plan file> [--save-result <file>] [--previous <file>]    (run in the folder of the repository the plan is for)
        calls the AI once, with tools to read and search the repository. decides pass or fail itself and prints the answer as short lines on stdout: "pass", or one line for each required finding. exits 0 when it passes, 1 when there is a required finding, 2 when it could not run.
        with --save-result, writes every finding and decision as one JSON to that file:
          {"findings": [{id, place, text}], "decisions": [{finding, required, reason}]}
        place is the name of the section and the number of the bullet in it, such as 仕様 2.
        with --previous, reviews again after a fix. the file is the --save-result JSON of the previous run plus "plan", the plan text it read. each required finding of it stays required unless the AI answers that it is fixed, a new finding on a bullet that did not change is made optional, and the JSON also has "previous": [{finding, place, text, fixed, reason}]. with no required finding and the same plan text, passes without calling the AI.
      a finding is required only when it shows what happens if the plan is built as written, citing a sentence of the plan or a file of the repository. one with nothing cited is made optional.
        exits 2 and says why on stderr if the plan file is missing, or an AI call fails, times out, or answers with something that is not JSON.
      REVIEW_AI                  the command that takes a prompt on stdin and prints the answer (default: the one in tools/lib/ask_ai.rb, given the tools Read, Grep and Glob)
      REVIEW_AI_TIMEOUT_SECONDS  seconds before a call is cut off (default: the one in tools/lib/ask_ai.rb)
    TEXT

    ONE_LINE_USAGE = "usage: review-plan <plan file> [--save-result <file>] [--previous <file>]"
    PROMPT = File.join(__dir__, "prompts", "plan.md")
    TOOLS = "Read,Grep,Glob"
    AGAIN = "<!-- 2回目から -->\n"

    def initialize(args)
      @args = args
    end

    def call
      return show_usage if usage_asked?
      raise Failed, "no such file: #{plan_file}" unless File.file?(plan_file)
      return finish(PlanReviewResult.new([], round:)) if round&.nothing_to_ask?
      ThinkingOffProxy.with_ai_env(ENV) { finish(read_plan(it)) }
    rescue Failed, OptionParser::ParseError, SystemCallError, ArgumentError => e
      warn "review-plan: #{e.message}"
      2
    end

    private

    def usage_asked? = ["-h", "--help"].include?(@args.first)

    def show_usage
      puts(USAGE)
      0
    end

    def read_plan(ai_env)
      answer = ask(ai_env)
      PlanReviewResult.new(answer.fetch("findings", nil), round:, previous: answer["previous"])
    end

    def finish(result)
      save_result(result)
      report(result)
    end

    def plan_text = @plan_text ||= File.read(plan_file, encoding: "UTF-8")

    def round = options[:previous] && (@round ||= PlanRound.new(options[:previous], plan_text))

    def options
      @options ||= {}.tap do |found|
        OptionParser.new do |o|
          o.on("--save-result=FILE") { found[:save_result] = it }
          o.on("--previous=FILE") { found[:previous] = it }
        end.parse!(@args)
      end
    end

    def plan_file
      options
      raise Failed, ONE_LINE_USAGE unless @args.size == 1
      @args.first
    end

    def ask(ai_env)
      schema = round ? AiAnswers::PLAN_ROUND : AiAnswers::PLAN_FINDINGS
      AskAi.call(prompt, command: ENV["REVIEW_AI"], env: ai_env, tools: TOOLS, schema:, seconds: Float(ENV.fetch("REVIEW_AI_TIMEOUT_SECONDS", AskAi::DEFAULT_SECONDS)))
    rescue AskAi::Error => e
      raise Failed, e.message
    end

    def prompt
      first, again = File.read(PROMPT, encoding: "UTF-8").split(AGAIN)
      "#{first}#{again if round}\n## 計画\n\n#{plan_text}\n#{PlanFiles.new(plan_text).call}#{round&.prompt_section}"
    end

    def save_result(result)
      File.write(options[:save_result], result.to_json) if options[:save_result]
    end

    def report(result)
      problems = result.problems
      puts(problems.empty? ? "pass" : problems)
      problems.empty? ? 0 : 1
    end
  end
end
