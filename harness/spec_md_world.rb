require_relative "../test/support/sandbox"

class SpecMdWorld < Sandbox
  COMMAND_LINE = /\A\$ /

  attr_reader :failed_with_stdout

  def replay(example_text)
    @failed_with_stdout = []
    example_text.slice_before(COMMAND_LINE).flat_map do |command_line, *expected_screen|
      before_command(expected_screen)
      result = run(["sh", "-c", command_line.delete_prefix("$ ")])
      @failed_with_stdout << command_line unless result.success? || result.stdout.empty?
      [command_line, *stderr_then_stdout(result), *("(exit #{result.exit_code})" unless result.success?)]
    end
  end

  def before_command(_expected_screen) = nil

  private

  def stderr_then_stdout(result) = result.stderr.lines(chomp: true) + result.stdout.lines(chomp: true)
end
