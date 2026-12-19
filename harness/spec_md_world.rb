require_relative "../test/support/sandbox"

class SpecMdWorld < Sandbox
  COMMAND_LINE = /\A\$ /
  HOOK_ENTRY = /\A\S/
  HOOK_STOPPED = 2
  HOOK_PASSED = 0
  REASON_LABEL = "理由"
  LABEL_GAP = { "止まる" => "  ", "通る" => "    ", "知らせて通る" => "  ", "確認を出す" => "  ", "差し戻す" => "  ", "壊れた" => "  ", REASON_LABEL => "    " }

  def failed_with_stdout = @failed_with_stdout ||= []

  def replay(example) = example.kind == "hook" ? replay_hook(example.text) : replay_commands(example.text)

  def before_command(_expected_screen) = nil
  def command_env = {}
  def command_folder = root
  def steady(line) = line
  def failed?(result) = !result.success?

  private

  def replay_commands(example_text)
    example_text.slice_before(COMMAND_LINE).flat_map do |command_line, *expected_screen|
      before_command(expected_screen)
      result = run(["sh", "-c", command_line.delete_prefix("$ ")], env: command_env, chdir: command_folder)
      failed_with_stdout << command_line if failed?(result) && !result.stdout.empty?
      [command_line, *stderr_then_stdout(result), *("(exit #{result.exit_code})" unless result.success?)]
    end
  end

  def replay_hook(example_text)
    reason = ""
    example_text.slice_before(HOOK_ENTRY).flat_map do |first, *continued|
      label, rest = first.split(/\s+/, 2)
      next reason.include?(rest) ? first : "#{REASON_LABEL}#{LABEL_GAP[REASON_LABEL]}#{reason}" if label == REASON_LABEL

      verdict, reason = judge([rest, *continued.map(&:strip)].join("\n"))
      [first.sub(/\A\S+\s+/) { "#{verdict}#{LABEL_GAP.fetch(verdict)}" }, *continued]
    end
  end

  def verdict_of(result, hook_label)
    if result.exit_code == HOOK_STOPPED && result.stderr.start_with?(hook_label) then "止まる"
    elsif result.exit_code == HOOK_PASSED && result.stderr.empty? then "通る"
    else "壊れた"
    end
  end

  def stderr_then_stdout(result) = (result.stderr.lines(chomp: true) + result.stdout.lines(chomp: true)).map { steady(it) }
end
