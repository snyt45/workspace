require_relative "sandbox"

class DocCheckSandbox < Sandbox
  SCRIPTS = File.join(DOTFILES, "claude/.claude/skills/doc/scripts")
  EXAMPLES = File.expand_path("~/.local/share/doc/examples")
  LINE = /\A(ok|ng)  (\S+)  (\d+) ≤ (\d+)  [\d.]+ms(?:  「(.*)」)?\z/
  Check = Data.define(:ok, :value, :limit, :seen)

  attr_reader :exit_code

  def brief_check(text) = checks(run_ruby(File.join(SCRIPTS, "brief_check.rb"), write("brief.md", text)))
  def page_check(html) = checks(run_ruby(File.join(SCRIPTS, "page_check.rb"), write("page.html", html)))
  def stopped(checks) = checks.reject { |_, check| check.ok }.keys.sort
  def measured(checks) = checks.transform_values(&:value)
  def limits(checks) = checks.transform_values(&:limit)
  def example(*parts) = File.read(File.join(EXAMPLES, *parts), encoding: "UTF-8")

  def examples_missing_message(folder)
    where = File.join(EXAMPLES, folder)
    "例のフォルダが無いので飛ばした: #{where}" unless File.directory?(where)
  end

  private

  def checks(run)
    @exit_code = run.exit_code
    lines = run.stdout.force_encoding("UTF-8").lines(chomp: true)
    lines.filter_map { LINE.match(it) }.to_h do |found|
      [found[2], Check.new(ok: found[1] == "ok", value: found[3].to_i, limit: found[4].to_i, seen: found[5].to_s)]
    end
  end
end
