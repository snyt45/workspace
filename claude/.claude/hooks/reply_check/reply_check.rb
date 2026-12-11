#!/opt/homebrew/opt/ruby/bin/ruby
require "json"

USAGE = <<~TEXT.freeze
  reply_check - Claude Code の Stop hook。返答の中の「確かめた」に付いた根拠を、この会話の記録と照合する。判断はしない。

    根拠の形    `コマンド` → `出力の一部`
    合格の条件  この会話に、そのコマンドを含む Bash の実行があり、
                その出力に「出力の一部」がそのまま入っている（空白の違いは無視）
    対象        確かめました・確認しました・確認済み・確かめた・確認した がある行だけ。
                「」の中、「確かめたこと」のような名詞の形、コードブロックの中は見ない
    結果        全部通れば「【hook reply_check】check n/n (12ms) ✓」を画面に1行。通らない行があれば、
                その行と理由を返して書き直させる（続けて2回目は止めない）
TEXT

HOOK_LABEL = "【hook reply_check】".freeze
OK = "ok".freeze
NO_EVIDENCE = "根拠なし".freeze
MISMATCH = "照合できない".freeze
SPACE = /[[:space:]]/.freeze
LINE_BREAK = /\r\n|\n|\r/.freeze
# 例: 確かめた。→ 当たる、確かめたこと → 当たらない
CLAIM = /確かめました|確認しました|確認済み|(?:確かめた|確認した)(?=[。、）)]|#{SPACE}|\z|ところ)/.freeze
QUOTE = /「[^」]*」/.freeze
EVIDENCE = /`([^`]+)`#{SPACE}*→#{SPACE}*`([^`]+)`/.freeze
FENCE = "```".freeze
REWRITE_REQUEST = "実行したコマンドと、その出力の一部を `コマンド` → `出力の一部` の形で同じ行に付けるか、確かめていないと書き直す。\n" \
                  "直した返事は、最初に「（hook reply_check の指摘で直す）」と1行書いてから。".freeze

def main
  return puts(USAGE) if ["-h", "--help"].include?(ARGV.first)
  hook = JSON.parse(STDIN.read)
  started = Process.clock_gettime(Process::CLOCK_MONOTONIC, :float_millisecond)
  verdicts = check(hook["last_assistant_message"] || "", hook.fetch("transcript_path"))
  elapsed_ms = Process.clock_gettime(Process::CLOCK_MONOTONIC, :float_millisecond) - started
  output = report(verdicts, elapsed_ms, hook["stop_hook_active"])
  puts JSON.generate(output) if output
end

# 例: [["照合できない", "確かめました（`mise run test` → `ok wt 9/9`）。"]]
def check(reply, transcript_path)
  runs = bash_runs(transcript_path)
  in_code = false
  reply.split(LINE_BREAK).each_with_object([]) do |line, verdicts|
    in_code = !in_code if trim(line).start_with?(FENCE)
    next if in_code || !CLAIM.match?(line.gsub(QUOTE, ""))
    verdicts << [judge(line, runs), trim(line)]
  end
end

def judge(line, runs)
  evidence = line.scan(EVIDENCE)
  return NO_EVIDENCE if evidence.empty?
  shown = evidence.all? do |command, output_part|
    runs.any? { |run_command, output| run_command.include?(command) && output.include?(without_spaces(output_part)) }
  end
  shown ? OK : MISMATCH
end

def report(verdicts, elapsed_ms, stop_hook_active)
  return nil if verdicts.empty?
  failed = verdicts.reject { |result, _line| result == OK }
  summary = format("%scheck %d/%d (%.0fms)", HOOK_LABEL, verdicts.size - failed.size, verdicts.size, elapsed_ms)
  return { "systemMessage" => "#{summary} ✓" } if failed.empty?
  failures = failed.map { |result, line| "- #{result}: #{line}" }.join("\n")
  return { "systemMessage" => "#{summary} ✗\n#{failures}" } if stop_hook_active
  # 理由: Claude Code は block の reason を画面にも出すので、systemMessage は1行だけにする
  { "systemMessage" => "#{summary} ✗", "decision" => "block",
    "reason" => "#{HOOK_LABEL}No evidence for lines that say you checked:\n#{failures}\n#{REWRITE_REQUEST}" }
end

# 例: [["mise run test", "[test]okwt5/5"]]
def bash_runs(transcript_path)
  commands = {}
  runs = []
  File.foreach(transcript_path, encoding: "UTF-8") do |record_line|
    content = (JSON.parse(record_line)["message"] || {})["content"]
    next unless content.is_a?(Array)
    content.grep(Hash).each do |part|
      if part["type"] == "tool_use" && part["name"] == "Bash"
        commands[part.fetch("id")] = part.fetch("input").fetch("command", "")
      elsif part["type"] == "tool_result" && commands.key?(part["tool_use_id"])
        runs << [commands[part["tool_use_id"]], without_spaces(output_text(part["content"]))]
      end
    end
  end
  runs
end

def output_text(content)
  return content if content.is_a?(String)
  return "" unless content.is_a?(Array)
  content.grep(Hash).map { |piece| piece.fetch("text", "") }.join
end

def trim(text)
  text.sub(/\A#{SPACE}+/, "").sub(/#{SPACE}+\z/, "")
end

def without_spaces(text)
  text.gsub(/#{SPACE}+/, "")
end

begin
  main
rescue => e
  warn "reply_check: #{e.message}"
  exit 1
end
