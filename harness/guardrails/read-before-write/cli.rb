require_relative "../lib/result"
require_relative "transcript"

module ReadBeforeWrite
  Need = Data.define(:pattern, :name, :file)

  class Cli
    USAGE = "hook - guardrails/read-before-write の hook。書く物に合う品質のスキルを読む前に、Edit や Write を止める"
    VAULT = File.expand_path("~/Library/Mobile Documents/iCloud~md~obsidian/Documents/my-vault")
    TEMP = %r{\A(?:/private)?/(?:tmp|var/tmp|var/folders)/}
    MEMORY = %r{/\.claude/projects/[^/]+/memory(?:/|\z)}
    CODE = /\.(?:rb|rake|js|jsx|ts|tsx|mjs|cjs|py|lua|vim|sh|bash|zsh|go|rs|swift|sql|css|html)\z/i
    REQUIRED = [
      Need.new(%r{(?:\A|/)docs/plans/.+\.yml\z}, "ears.md", "~/.claude/skills/write-plan/ears.md"),
      Need.new(/\.md\z/i, "writing-rules", "~/.claude/skills/writing-rules/SKILL.md"),
      Need.new(/\.md\z/i, "nihongo", "~/.claude/skills/nihongo/SKILL.md"),
      Need.new(CODE, "design-principles", "~/.claude/skills/design-principles/SKILL.md")
    ].freeze

    def initialize(hook) = @hook = hook

    def call
      path = @hook.dig(:tool_input, :file_path)
      path = File.expand_path(path, @hook[:cwd] || Dir.pwd) if path
      return Guardrails::Result.none if path.nil? || ignored?(path)
      needed = REQUIRED.select { |need| path.match?(need.pattern) }
      return Guardrails::Result.none if needed.empty?
      read = Transcript.new(transcript_path).read_items(needed)
      missing = needed.reject { |need| read.include?(need.name) }
      return Guardrails::Result.none if missing.empty?
      Guardrails::Result.deny("read before write", missing_reason(missing))
    end

    private

    def transcript_path
      conversation = @hook[:transcript_path]
      agent_id = @hook[:agent_id]
      return conversation unless agent_id
      Dir.glob("#{conversation.to_s.delete_suffix('.jsonl')}/subagents/**/agent-#{agent_id}.jsonl").first
    end

    def ignored?(path)
      path.start_with?("#{VAULT}/") ||
        path.match?(MEMORY) ||
        path.match?(TEMP)
    end

    def missing_reason(missing)
      "Read #{missing.map { |need| "#{need.name} at #{need.file}" }.join(', ')} first. Then retry the same write."
    end
  end
end
