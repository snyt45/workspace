#!/usr/bin/ruby
require "json"

PURPOSE = <<~TEXT.freeze
  reply_check - Claude Code の Stop hook。返答の中の「確かめた」に付いた根拠を、この会話の記録と照合する。判断はしない。

    根拠の形    `コマンド` → `出力の一部`
    合格の条件  この会話に、そのコマンドを含む Bash の実行があり、
                その出力に「出力の一部」がそのまま入っている（空白の違いは無視）
    対象        確かめました・確認しました・確認済み・確かめた・確認した がある行だけ。
                「」で囲んだ中の語は見ない（「確かめた」と引用しただけでは主張にならない）。
                「確かめたこと」のように名詞になる形と、コードブロックの中は見ない
    結果        対象の行が無ければ何も出さない。全部通れば「check n/n ✓」を画面に1行。
                通らない行があれば、その行と理由を画面とモデルに返し、書き直させる（続けて2回目は止めない）
TEXT

HOOK_LABEL = "【hook reply_check】".freeze
OK = "ok".freeze
NO_EVIDENCE = "根拠なし".freeze
MISMATCH = "照合できない".freeze
SPACE = /[[:space:]]/.freeze
REWRITE_REQUEST = "実行したコマンドと、その出力の一部を `コマンド` → `出力の一部` の形で同じ行に付けるか、確かめていないと書き直す。\n" \
                  "直した返事は、最初に「（hook reply_check の指摘で直す）」と1行書いてから。".freeze

def main
  return puts(PURPOSE) if ARGV.include?("--help")
  hook = JSON.parse(STDIN.read)
  verdicts, elapsed_ms = measure_ms { check(hook["last_assistant_message"] || "", hook.fetch("transcript_path")) }
  output = report(verdicts, elapsed_ms, hook["stop_hook_active"])
  print_json(output) if output
end

def check(reply, transcript_path)
  transcript = Transcript.new(read_jsonl(transcript_path))
  claim_lines(reply).map { |line| Verdict.new(line, judge(line, transcript)) }
end

def claim_lines(reply)
  in_code = false
  ReplyLine.split(reply).select do |line|
    in_code = !in_code if line.fence?
    !in_code && line.claim?
  end
end

def judge(line, transcript)
  return NO_EVIDENCE if line.evidence.empty?
  line.evidence.all? { |evidence| transcript.shows?(evidence) } ? OK : MISMATCH
end

def report(verdicts, elapsed_ms, stop_hook_active)
  return nil if verdicts.empty?
  failed = verdicts.reject(&:ok?)
  summary = format("%scheck %d/%d (%.0fms)", HOOK_LABEL, verdicts.size - failed.size, verdicts.size, elapsed_ms)
  return { "systemMessage" => "#{summary} ✓" } if failed.empty?
  failures = failed.map(&:to_s).join("\n")
  return { "systemMessage" => "#{summary} ✗\n#{failures}" } if stop_hook_active
  # 理由: Claude Code は block の reason を画面にも出すので、systemMessage は1行だけにする
  { "systemMessage" => "#{summary} ✗", "decision" => "block",
    "reason" => "#{HOOK_LABEL}確かめたと書いた行に根拠が無い:\n#{failures}\n#{REWRITE_REQUEST}" }
end

class ReplyLine
  LINE_BREAK = /\r\n|\n|\r/.freeze
  CLAIM_POLITE = /確かめました|確認しました|確認済み/.freeze
  # 例: 確かめた。→ 当たる、確かめたこと → 当たらない
  CLAIM_PLAIN = /(?:確かめた|確認した)(?=[。、）)]|#{SPACE}|\z|ところ)/.freeze
  QUOTE = /「[^」]*」/.freeze
  EVIDENCE = /`([^`]+)`#{SPACE}*→#{SPACE}*`([^`]+)`/.freeze
  FENCE = "```".freeze

  def self.split(reply)
    reply.split(LINE_BREAK).map { |text| new(text) }
  end

  def initialize(text)
    @text = text
  end

  def fence?
    @text.sub(/\A#{SPACE}+/, "").start_with?(FENCE)
  end

  def claim?
    text = @text.gsub(QUOTE, "")
    CLAIM_POLITE.match?(text) || CLAIM_PLAIN.match?(text)
  end

  def evidence
    @text.scan(EVIDENCE).map { |command, output_part| Evidence.new(command, output_part) }
  end

  def stripped
    @text.sub(/\A#{SPACE}+/, "").sub(/#{SPACE}+\z/, "")
  end
end

Evidence = Struct.new(:command, :output_part)

Verdict = Struct.new(:line, :result) do
  def ok?
    result == OK
  end

  # 例: - 照合できない: 確かめました（`mise run check:wt` → `ok wt 9/9`）。
  def to_s
    "- #{result}: #{line.stripped}"
  end
end

class Transcript
  def initialize(records)
    @bash_commands = {}
    @runs = []
    records.each { |record| parts_of(record).each { |part| add(part) } }
  end

  def shows?(evidence)
    @runs.any? { |run| run.shows?(evidence) }
  end

  private

  def parts_of(record)
    message = record["message"] || {}
    content = message["content"] || []
    content.is_a?(Array) ? content.select { |part| part.is_a?(Hash) } : []
  end

  def add(part)
    if part["type"] == "tool_use" && part["name"] == "Bash"
      @bash_commands[part.fetch("id")] = part.fetch("input").fetch("command", "")
    elsif part["type"] == "tool_result" && @bash_commands.key?(part["tool_use_id"])
      @runs << Run.new(@bash_commands[part["tool_use_id"]], output_text(part["content"]))
    end
  end

  def output_text(content)
    return content if content.is_a?(String)
    return "" unless content.is_a?(Array)
    content.select { |piece| piece.is_a?(Hash) }.map { |piece| piece.fetch("text", "") }.join
  end
end

class Run
  def initialize(command, output)
    @command = command
    @output = without_spaces(output)
  end

  def shows?(evidence)
    @command.include?(evidence.command) && @output.include?(without_spaces(evidence.output_part))
  end
end

def read_jsonl(path)
  File.foreach(path, encoding: "UTF-8").map { |line| JSON.parse(line) }
end

def measure_ms
  started = Process.clock_gettime(Process::CLOCK_MONOTONIC, :float_millisecond)
  value = yield
  [value, Process.clock_gettime(Process::CLOCK_MONOTONIC, :float_millisecond) - started]
end

def print_json(object)
  puts JSON.generate(object)
end

def without_spaces(text)
  text.gsub(/#{SPACE}+/, "")
end

begin
  main
rescue => e
  warn "reply_check: #{e.message}"
end
