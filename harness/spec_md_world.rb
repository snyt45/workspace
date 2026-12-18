require_relative "../test/support/sandbox"

class SpecMdWorld < Sandbox
  COMMAND_LINE = /\A\$ /
  HOOK_ENTRY = /\A\S/
  REASON_LABEL = "理由"
  LABEL_GAP = { "止まる" => "  ", "通る" => "    ", "壊れた" => "  ", REASON_LABEL => "    " }

  def failed_with_stdout = @failed_with_stdout ||= []

  def replay(example) = example.kind == "hook" ? replay_hook(example.text) : replay_commands(example.text)

  def before_command(_expected_screen) = nil

  private

  def replay_commands(example_text)
    example_text.slice_before(COMMAND_LINE).flat_map do |command_line, *expected_screen|
      before_command(expected_screen)
      result = run(["sh", "-c", command_line.delete_prefix("$ ")])
      failed_with_stdout << command_line unless result.success? || result.stdout.empty?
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

  def stderr_then_stdout(result) = result.stderr.lines(chomp: true) + result.stdout.lines(chomp: true)
end
