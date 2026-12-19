#!/opt/homebrew/opt/ruby/bin/ruby
require "json"

USAGE = <<~TEXT
  quiz_form.rb - skills/teach の Claude Code PreToolUse hook（AskUserQuestion）。quiz の形が skills/teach/quiz.md の決まりと違えば、出す前に止め、直す所を stderr に出して exit 2。
  quiz は、metadata.source が quiz: で始まる問い。そうでない問いは、何も出さずに通す。見るのは形だけ。
    問いは1つ / 選択肢は4つで最後が わからない / quiz: の後が JSON で、鍵が問いの文と同じで、answer と why がある
    answer が わからない 以外の選択肢の label / 太字は わからない を除く選択肢の全部にあるか、全部に無い
TEXT

HOOK_LABEL = "【skills/teach】"
KEY_PREFIX = "quiz:"
UNSURE = "わからない"
OPTION_COUNT = 4
BOLD = /\*\*[^*]+\*\*/

def stop(reasons)
  warn "#{HOOK_LABEL}#{reasons.join("\n")}"
  exit 2
end

def answer_keys(source)
  keys = JSON.parse(source.delete_prefix(KEY_PREFIX))
  keys.is_a?(Hash) ? keys : nil
rescue JSON::ParserError
  nil
end

def option_reasons(question)
  labels = question.fetch("options", []).map { it["label"].to_s }
  found = []
  found << "選択肢は#{OPTION_COUNT}つで、最後を「#{UNSURE}」にする（いまは#{labels.size}つで、最後は「#{labels.last}」）" unless labels.size == OPTION_COUNT && labels.last == UNSURE
  bold = labels.reject { it == UNSURE }.map { it.match?(BOLD) }
  found << "太字は、「#{UNSURE}」を除く選択肢の全部に付けるか、全部に付けない" unless bold.uniq.size <= 1
  [found, labels]
end

def key_reasons(question, keys, labels)
  key = keys[question["question"]]
  return ["metadata.source の鍵が、問いの文「#{question['question']}」と一字一句同じではない"] unless key.is_a?(Hash)

  found = %w[answer why].reject { key[it].is_a?(String) && !key[it].empty? }.map { "鍵に #{it} が無い" }
  found << "answer「#{key['answer']}」が、「#{UNSURE}」以外の選択肢の label のどれとも同じではない" if key["answer"].is_a?(String) && !(labels - [UNSURE]).include?(key["answer"])
  found
end

def main
  return puts(USAGE) if ["-h", "--help"].include?(ARGV.first)

  tool_input = JSON.parse(STDIN.read).fetch("tool_input", {})
  source = (tool_input["metadata"] || {})["source"].to_s
  return unless source.start_with?(KEY_PREFIX)

  questions = tool_input.fetch("questions", [])
  reasons = []
  reasons << "問いは1回に1つだけ（いまは#{questions.size}つ）。採点しない問いとも混ぜない" unless questions.size == 1
  keys = answer_keys(source)
  reasons << "metadata.source の #{KEY_PREFIX} の後が、問いの文を鍵にした JSON として読めない" unless keys
  questions.each do |question|
    found, labels = option_reasons(question)
    reasons.concat(found)
    reasons.concat(key_reasons(question, keys, labels)) if keys
  end
  stop(reasons.uniq + ["直し方は skills/teach/quiz.md"]) unless reasons.empty?
end

begin
  main
rescue => e
  warn "quiz_form.rb: #{e.message}"
  exit 1
end
