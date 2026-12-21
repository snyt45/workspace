require "json"
require_relative "ask_ai"
require_relative "../../test/sandbox"

module AskAiContract
  USAGE = <<~TEXT
    ask_ai_contract - check that the fake claude in test/sandbox.rb answers the way the real claude does
    usage: ask_ai_contract
      asks the same short question of the real claude and of the fake claude, through the same command AskAi builds (with a JSON schema). prints one line for each difference, or "same".
      exits 0 when both answers have the same envelope keys and AskAi reads both into the same shape, 1 when they differ, 2 when the real claude could not be asked.
      calls the real claude, so gate check and harness/test/run do not run it. run it by hand once a month, and when claude is upgraded.
  TEXT

  class Cli
    def initialize(args, contract: Contract.new)
      @args = args
      @contract = contract
    end

    def call
      return show_usage if ["-h", "--help"].include?(@args.first)
      differences = @contract.differences
      puts(differences.empty? ? "same" : differences)
      differences.empty? ? 0 : 1
    rescue AskAi::Error => e
      warn "ask_ai_contract: #{e.message}"
      2
    end

    private

    def show_usage
      puts(USAGE)
      0
    end
  end

  class Contract
    ROLE_MARKER = "# 役: 契約"
    QUESTION = "#{ROLE_MARKER}\n\nanswer with the word ok in the field answer.\n"
    SCHEMA = { type: "object", properties: { answer: { type: "string" } }, required: ["answer"] }
    ENVELOPE_KEYS = %w[type subtype is_error result structured_output]
    SECONDS = 120

    def initialize(real_answer: -> { ask_with_path(ENV.fetch("PATH")) })
      @real_answer = real_answer
    end

    def differences
      real = @real_answer.call
      fake = fake_answer
      envelope_differences(real, fake) + shape_differences(real, fake)
    end

    private

    def fake_answer
      sandbox = Sandbox.new
      sandbox.fake_claude(roles: { ROLE_MARKER => "contract" })
      sandbox.write("ai/contract.json", JSON.generate("answer" => "ok"))
      ask_with_path("#{sandbox.path('bin')}:#{ENV.fetch('PATH')}")
    ensure
      sandbox&.cleanup
    end

    def ask_with_path(path)
      saved = ENV["PATH"]
      ENV["PATH"] = path
      raw = AskAi.run(AskAi.command_with("Read", SCHEMA), QUESTION, SECONDS, "claude").first
      { envelope: JSON.parse(raw), read: AskAi.parse(raw, "claude", 200) }
    rescue JSON::ParserError
      raise AskAi::Error, "claude did not answer with JSON"
    ensure
      ENV["PATH"] = saved
    end

    def envelope_differences(real, fake)
      ENVELOPE_KEYS.filter_map do |key|
        a, b = real[:envelope][key], fake[:envelope][key]
        "envelope key #{key}: real #{describe(a)}, fake #{describe(b)}" unless a.class == b.class
      end
    end

    def shape_differences(real, fake)
      real[:read].keys.sort == fake[:read].keys.sort ? [] : ["AskAi reads keys #{real[:read].keys.sort} from the real claude and #{fake[:read].keys.sort} from the fake"]
    end

    def describe(value) = value.nil? ? "missing" : value.class
  end
end
