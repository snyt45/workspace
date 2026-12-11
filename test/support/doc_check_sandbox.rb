require_relative "sandbox"

class DocCheckSandbox < Sandbox
  SCRIPTS = File.join(DOTFILES, "claude/.claude/skills/doc/scripts")
  EXAMPLES = File.expand_path("~/.local/share/doc/examples")
  LINE = /\A(ok|ng)  (\S+)  (\d+) ≤ (\d+)  [\d.]+ms(?:  「(.*)」)?\z/.freeze
  Check = Struct.new(:ok, :value, :limit, :seen)

  attr_reader :exit_code

  def brief_check(text)
    checks(run_ruby(File.join(SCRIPTS, "brief_check.rb"), write("brief.md", text)))
  end

  def page_check(html)
    checks(run_ruby(File.join(SCRIPTS, "page_check.rb"), write("page.html", html)))
  end

  def stopped(checks)
    checks.reject { |_, check| check.ok }.keys.sort
  end

  def measured(checks)
    checks.map { |name, check| [name, check.value] }.to_h
  end

  def limits(checks)
    checks.map { |name, check| [name, check.limit] }.to_h
  end

  def example(*parts)
    File.read(File.join(EXAMPLES, *parts), encoding: "UTF-8")
  end

  def examples_missing_message(folder)
    where = File.join(EXAMPLES, folder)
    "例のフォルダが無いので飛ばした: #{where}" unless File.directory?(where)
  end

  private

  def checks(run)
    @exit_code = run.exit_code
    lines = run.stdout.force_encoding("UTF-8").lines(chomp: true)
    lines.map { |line| LINE.match(line) }.compact.map do |found|
      [found[2], Check.new(found[1] == "ok", found[3].to_i, found[4].to_i, found[5].to_s)]
    end.to_h
  end
end
