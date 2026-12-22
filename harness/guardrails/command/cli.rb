require "json"
require_relative "wide_rm"

module Command
  class Cli
    USAGE = <<~TEXT
      hook - guardrails/command の Claude Code PreToolUse hook（Bash）。本番と「反映」の操作と、広すぎる対象の削除を止め、理由を stderr に出して exit 2。
      本番の語は同じフォルダの production-words（書き方は production-words.sample）。無い・空なら全部の Bash を止める。
    TEXT

    HOOK_LABEL = "【guardrails/command】"
    WORDS_FILE = File.join(__dir__, "production-words")
    STOPPED = 2

    BY_USER = "is run by the user. Up to a dry run or a sandbox read"
    BULK_BY_USER = "is run by the user (the app and the tools go up together)"
    COMMAND_START = "(?:^|[[:space:]&;|])"
    WORD_END = "(?:[[:space:]]|$)"

    RUN_BY_USER = [
      ["kubectl config", /#{COMMAND_START}kubectl[[:space:]]+config#{WORD_END}/, BY_USER],
      ["kubectl apply", /#{COMMAND_START}kubectl[[:space:]]+apply#{WORD_END}/, BY_USER],
      ["terraform apply", /#{COMMAND_START}terraform[[:space:]]+apply#{WORD_END}/, BY_USER],
      ["--apply", /(?:^|[[:space:]])--apply#{WORD_END}/, BY_USER],
      ["brew bundle / brew upgrade", /#{COMMAND_START}brew[[:space:]]+(?:bundle|upgrade)#{WORD_END}/, BULK_BY_USER],
      ["mise run setup / packages / tools", /#{COMMAND_START}mise[[:space:]]+(?:run|r)[[:space:]]+(?:setup|packages|tools)#{WORD_END}/, BULK_BY_USER]
    ].freeze

    def initialize(args, input:)
      @args = args
      @input = input
    end

    def call
      return show_usage if usage_asked?
      reason = stop_reason
      reason ? stop(reason) : 0
    end

    private

    def usage_asked? = ["-h", "--help"].include?(@args.first)

    def show_usage
      puts(USAGE)
      0
    end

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
      name, _pattern, by = RUN_BY_USER.find { |_name, pattern, _by| command.match?(pattern) }
      "#{name} #{by}" if name
    end

    def wide_rm_reason
      finding = WideRm.new(command).finding
      "this delete is too broad: #{finding}. Name the specific files or folders to delete" if finding
    end

    def stop(reason)
      warn "#{HOOK_LABEL}#{reason}"
      STOPPED
    end

    def command
      @command ||= JSON.parse(@input.read).dig("tool_input", "command").to_s
    end

    def production_words
      @production_words ||= words_in_file.reject { it.empty? || it.start_with?("#") }
    end

    def words_in_file
      File.exist?(WORDS_FILE) ? File.readlines(WORDS_FILE, chomp: true).map(&:strip) : []
    end
  end
end
