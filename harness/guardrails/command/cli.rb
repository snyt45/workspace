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
    QUOTING = /\\\n|\$(?=['"])|['"\\`]/
    TOOL_OPTIONS = /(?:[[:space:]]+-[^[:space:];&|]+(?:[[:space:]]+(?:"[^"]*"|'[^']*'|[^-[:space:];&|][^[:space:];&|]*))?)*/
    RUN_BY_USER = [
      ["kubectl config", /#{COMMAND_START}kubectl#{TOOL_OPTIONS}[[:space:]]+config#{WORD_END}/, BY_USER],
      ["kubectl apply", /#{COMMAND_START}kubectl#{TOOL_OPTIONS}[[:space:]]+apply#{WORD_END}/, BY_USER],
      ["terraform apply", /#{COMMAND_START}terraform#{TOOL_OPTIONS}[[:space:]]+apply#{WORD_END}/, BY_USER],
      ["--apply", /(?:^|[[:space:]])--apply#{WORD_END}/, BY_USER],
      ["brew bundle / brew upgrade", /#{COMMAND_START}brew[[:space:]]+(?:bundle(?![[:space:]]+(?:check|list)\b)|upgrade)#{WORD_END}/, BULK_BY_USER],
      ["mise run setup / packages / tools", /#{COMMAND_START}mise[[:space:]]+(?:run|r)[[:space:]]+(?:setup|packages|tools)#{WORD_END}/, BULK_BY_USER]
    ].freeze
    TALK_COMMANDS = ["echo", "printf", "cat", "grep", "rg", "git commit", "git grep", "git log", "hc send"].freeze
    KEYWORDS = %w[if then elif else do while until ! {].freeze
    ASSIGNMENT = /\A[A-Za-z_]\w*=/
    CAT_HEREDOC = /"[ \t]*\$[(]cat <<'(\w+)'[ \t]*(?=\n)((?:(?!\n\1\b).)*)\n\1[ \t]*\n\s*\)"/m
    SCRIPT_SHELLS = %w[sh bash zsh].freeze
    SHELL_WORDS = %w[sh bash zsh dash ksh fish su eval ssh].freeze

    def initialize(hook) = @hook = hook
    def call = ((reason = stop_reason) ? Guardrails::Result.stop(reason) : Guardrails::Result.none)

    private

    def stop_reason = words_missing_reason || reason_for(command)

    def reason_for(text)
      parsed = ExecutedText.new(text.gsub(CAT_HEREDOC) { "\"#{$2.strip.delete("'\"`$\\")}\"" })
      return whole_reason(text) unless parsed.readable? && !parsed.opaque?
      parts = parsed.parts.map { |part| [part, *strip(part.words)] }
      return whole_reason(text) if parts.any? { |part, _prefix, words| moves_strings?(part, words) }
      parts.lazy.filter_map { |part, prefix, words| part_reason(part, prefix, words) }.first ||
        parsed.quoted_substitutions.lazy.filter_map { |inner| reason_for(inner) }.first
    end

    def part_reason(part, prefix, words)
      return production_word_reason(part.words.join(" ")) if words.empty?
      return production_word_reason(prefix.join(" ")) if talk?(words)
      line = masked_line(words)
      wide_line = words.any? { %w[rm find].include?(File.basename(it)) } ? words.join(" ") : line
      production_word_reason(part.words.join(" ")) || by_user_reason([line]) || wide_rm_reason(wide_line)
    end

    def masked_line(words) = words.map { |it| it.match?(/\s/) ? "#{it[/\A[^=\s]+=/]}\"x\"" : it }.join(" ")

    def moves_strings?(part, words)
      return false if talk?(words)
      return true if words.any? { |it| (name = File.basename(it)).start_with?("$") && name != "$" }
      return true if words.any? { File.basename(it) == "xargs" } || (words.any? { File.basename(it) == "find" } && words.any? { %w[-exec -execdir].include?(it) })
      head = words[0] && File.basename(words[0])
      return true if head == "watch" || (head == "env" && words.any? { it == "-S" })
      return true if %w[sudo doas].include?(head) && words.any? { %w[-s -i].include?(it) }
      return true if %w[. source].include?(head)
      shell = words.index { |it| SHELL_WORDS.include?(File.basename(it)) }
      shell && !(SCRIPT_SHELLS.include?(File.basename(words[shell])) && script_only?(part, words.drop(shell)))
    end

    def script_only?(part, words) = !part.stdin && words.drop(1).none? { it.match?(/\A-[A-Za-z]*c[A-Za-z]*\z/) }

    def talk?(words)
      lead = words[0, 2] == %w[git -C] ? ["git", *words.drop(3)] : words
      TALK_COMMANDS.include?(lead[0]) || TALK_COMMANDS.include?(lead.first(2).join(" "))
    end

    def strip(words)
      rest = words.drop_while { KEYWORDS.include?(it) || it.match?(ASSIGNMENT) }
      [words.first(words.size - rest.size), rest]
    end

    def by_user_reason(texts)
      hit = RUN_BY_USER.find { |_name, pattern, _by| texts.any? { pattern.match?(it) } }
      "#{hit[0]} #{hit[2]}" if hit
    end

    def whole_reason(text)
      production_word_reason(text) || by_user_reason([text, text.gsub("\\n", " ").gsub(QUOTING, "")]) || wide_rm_reason(text)
    end

    def production_word_reason(text) = (word = production_words.find { text.include?(it) }) && "do not touch production (#{word}). The user checks production values"
    def wide_rm_reason(text) = (finding = WideRm.new(text).finding) && "this delete is too broad: #{finding}. Name the specific files or folders to delete"

    def words_missing_reason
      return unless production_words.empty?
      "The production words file #{WORDS_FILE} is missing or empty, so Bash is stopped. Ask the user to copy production-words.sample in the same folder to production-words and rewrite it with the production cluster names and AWS account IDs"
    end

    def command = (@command ||= @hook.dig(:tool_input, :command).to_s)
    def production_words = (@production_words ||= words_in_file.reject { it.empty? || it.start_with?("#") })
    def words_in_file = File.exist?(WORDS_FILE) ? File.readlines(WORDS_FILE, chomp: true).map(&:strip) : []
  end
end
