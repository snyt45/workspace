require_relative "sandbox"

class LintSandbox < Sandbox
  LINT = File.join(DOTFILES, "claude/.claude/skills/essence/scripts/lint.rb")

  attr_reader :result

  def lint(text, type: nil)
    @result = run_ruby(LINT, *(type ? ["--type", type] : []), write("draft.md", text))
    findings
  end

  def lint_stdin(text)
    @result = run_ruby(LINT, input: text)
    findings
  end

  private

  def findings
    @result.stdout.force_encoding("UTF-8").lines(chomp: true).map { |line| line.sub(/\A.*?draft\.md|\A-/, "") }
  end
end
