class StartingState < SpecMdWorld
  HOOK = File.join(DOTFILES, "harness/skills/teach/scripts/quiz_form.rb")
  HOOK_LABEL = "【skills/teach】"
  SOURCE_LINE = /\Asource:\s*(?<source>.*)\z/

  def initialize(_state)
    super()
    FileUtils.ln_s(HOOK, path("bin/hook"))
  end

  def judge(command)
    lines = command.lines(chomp: true)
    source = lines.last.match(SOURCE_LINE)&.[](:source)
    questions = (source ? lines[0...-1] : lines).map { question_of(it) }
    metadata = source ? { "source" => source } : {}
    result = run_ruby(HOOK, input: { tool_input: { questions:, metadata: } }.to_json)
    [verdict_of(result, HOOK_LABEL), result.stderr]
  end

  private

  def question_of(line)
    text, labels = line.split(" | ", 2)
    { "question" => text, "options" => labels.split(" / ").map { { "label" => it } } }
  end
end
