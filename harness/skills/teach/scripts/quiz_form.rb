#!/opt/homebrew/opt/ruby/bin/ruby
require "json"
require_relative "quiz_source"

USAGE = <<~TEXT
  quiz_form.rb - skills/teach の Claude Code PreToolUse hook（AskUserQuestion）。quiz の形が skills/teach/quiz.md の決まりと違えば、出す前に止め、直す所を stderr に出して exit 2。
  quiz は、metadata.source が quiz: で始まる問い。そうでない問いは、何も出さずに通す。見るのは形だけ。
    問いは1つ / 選択肢は4つで最後が わからない / quiz: の後が JSON で、鍵が問いの文と同じで、answer と why がある
    answer が わからない 以外の選択肢の label / 太字は わからない を除く選択肢の全部にあるか、全部に無い
TEXT

class QuizForm
  HOOK_LABEL = "【skills/teach】"
  OPTION_COUNT = 4
  BOLD = /\*\*[^*]+\*\*/

  def initialize(tool_input)
    @tool_input = tool_input
    @source = QuizSource.new(tool_input)
  end

  def call
    return unless @source.quiz?
    reasons = form_reasons.uniq
    stop(reasons + ["直し方は skills/teach/quiz.md"]) unless reasons.empty?
  end

  private

  def form_reasons
    reasons = []
    reasons << "問いは1回に1つだけ（いまは#{questions.size}つ）。採点しない問いとも混ぜない" unless questions.size == 1
    reasons << "metadata.source の #{QuizSource::KEY_PREFIX} の後が、問いの文を鍵にした JSON として読めない" unless keys
    questions.each { reasons.concat(question_reasons(it)) }
    reasons
  end

  def questions = @tool_input.fetch("questions", [])

  def keys
    return @keys if defined?(@keys)
    found = @source.keys
    @keys = found.is_a?(Hash) ? found : nil
  rescue JSON::ParserError
    @keys = nil
  end

  def question_reasons(question)
    labels = question.fetch("options", []).map { it["label"].to_s }
    reasons = option_reasons(labels)
    reasons.concat(key_reasons(question, labels)) if keys
    reasons
  end

  def option_reasons(labels)
    found = []
    found << "選択肢は#{OPTION_COUNT}つで、最後を「#{QuizSource::UNSURE}」にする（いまは#{labels.size}つで、最後は「#{labels.last}」）" unless labels.size == OPTION_COUNT && labels.last == QuizSource::UNSURE
    bold = labels.reject { it == QuizSource::UNSURE }.map { it.match?(BOLD) }
    found << "太字は、「#{QuizSource::UNSURE}」を除く選択肢の全部に付けるか、全部に付けない" unless bold.uniq.size <= 1
    found
  end

  def key_reasons(question, labels)
    key = keys[question["question"]]
    return ["metadata.source の鍵が、問いの文「#{question['question']}」と一字一句同じではない"] unless key.is_a?(Hash)

    found = %w[answer why].reject { key[it].is_a?(String) && !key[it].empty? }.map { "鍵に #{it} が無い" }
    found << "answer「#{key['answer']}」が、「#{QuizSource::UNSURE}」以外の選択肢の label のどれとも同じではない" if key["answer"].is_a?(String) && !(labels - [QuizSource::UNSURE]).include?(key["answer"])
    found
  end

  def stop(reasons)
    warn "#{HOOK_LABEL}#{reasons.join("\n")}"
    exit 2
  end
end

begin
  if ["-h", "--help"].include?(ARGV.first)
    puts USAGE
  else
    QuizForm.new(JSON.parse(STDIN.read).fetch("tool_input", {})).call
  end
rescue => e
  warn "quiz_form.rb: #{e.message}"
  exit 1
end
