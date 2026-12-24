require_relative "../lib/result"
require_relative "executed_text"
require_relative "wide_rm"

module Command
  class Cli
    USAGE = "hook - guardrails/command の hook。本番の操作と、まとめて変える・消すコマンドを止める"

    WORDS_FILE = File.join(__dir__, "production-words")

    BY_USER = "is run by the user. Up to a dry run or a sandbox read"
    BULK_BY_USER = "is run by the user (the app and the tools go up together)"
    COMMAND_START = "(?:^|[[:space:]&;|()])"
    WORD_END = "(?:[[:space:]&;|)<>]|$)"
    QUOTING = /\\\n|\$(?=['"])|['"\\]/
    TOOL_OPTIONS = /(?:[[:space:]]+-[^[:space:];&|]+(?:[[:space:]]+(?:"[^"]*"|'[^']*'|[^-[:space:];&|][^[:space:];&|]*))?)*/

    RUN_BY_USER = [
      ["kubectl config", /#{COMMAND_START}kubectl#{TOOL_OPTIONS}[[:space:]]+config#{WORD_END}/, BY_USER],
      ["kubectl apply", /#{COMMAND_START}kubectl#{TOOL_OPTIONS}[[:space:]]+apply#{WORD_END}/, BY_USER],
      ["terraform apply", /#{COMMAND_START}terraform#{TOOL_OPTIONS}[[:space:]]+apply#{WORD_END}/, BY_USER],
      ["--apply", /(?:^|[[:space:]])--apply#{WORD_END}/, BY_USER],
      ["brew bundle / brew upgrade", /#{COMMAND_START}brew[[:space:]]+(?:bundle(?![[:space:]]+(?:check|list)\b)|upgrade)#{WORD_END}/, BULK_BY_USER],
      ["mise run setup / packages / tools", /#{COMMAND_START}mise[[:space:]]+(?:run|r)[[:space:]]+(?:setup|packages|tools)#{WORD_END}/, BULK_BY_USER]
    ].freeze

    def initialize(hook)
      @hook = hook
    end

    def call
      reason = stop_reason
      reason ? Guardrails::Result.stop(reason) : Guardrails::Result.none
    end

    private

    def stop_reason
      words_missing_reason || production_word_reason || run_by_user_reason || wide_rm_reason
    end

    def words_missing_reason
      return unless production_words.empty?
      "The production words file #{WORDS_FILE} is missing or empty, so Bash is stopped. " \
        "Ask the user to copy production-words.sample in the same folder to production-words " \
        "and rewrite it with the production cluster names and AWS account IDs"
    end

    def production_word_reason
      word = production_words.find { command.include?(it) }
      "do not touch production (#{word}). The user checks production values" if word
    end

    def run_by_user_reason
      name, _pattern, by = RUN_BY_USER.find { |_name, pattern, _by| command.match?(pattern) || unquoted_command.match?(pattern) }
      "#{name} #{by}" if name
    end

    def wide_rm_reason
      finding = WideRm.new(command).finding
      "this delete is too broad: #{finding}. Name the specific files or folders to delete" if finding
    end

    def command
      @command ||= ExecutedText.new(@hook.dig(:tool_input, :command).to_s).rest
    end

    def unquoted_command
      @unquoted_command ||= command.gsub("\\n", " ").gsub(QUOTING, "")
    end

    def production_words
      @production_words ||= words_in_file.reject { it.empty? || it.start_with?("#") }
    end

    def words_in_file
      File.exist?(WORDS_FILE) ? File.readlines(WORDS_FILE, chomp: true).map(&:strip) : []
    end
  end
end
