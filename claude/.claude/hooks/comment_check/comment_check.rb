#!/usr/bin/ruby
require "fileutils"
require "json"
require "tmpdir"

PURPOSE = <<~TEXT.freeze
  comment_check - Claude Code の PostToolUse hook（Edit|Write）。編集で足された行のコメントを差し戻す。
  stdin の JSON から、編集で足された行を見る。コメントがあれば
  {"systemMessage", "decision": "block", "reason"} を出し、Claude に消させる。

    「理由:」「例:」で始まるコメント  同じセッションの同じファイルの同じ行につき、1回目だけ差し戻す
    shebang と道具への指示            通す（eslint、rubocop:、noqa など）
TEXT

HOOK_LABEL = "【hook comment_check】".freeze
BANNED_ADVICE = "回避策を説明するコメントなら、コメントを名前に移さず、回避策そのものをファーストプリンシプルで直す（要らなければ消す）。" \
                "ほかは、消すか、名前と構造で表す。" \
                "「理由: 」で残してよいのは、外の道具の癖のように自分のコードでは直せない物だけ（出力の例は「例: 」）。".freeze
FIX_FIRST = "直す前に「（hook comment_check の指摘で直す）」と1行書く。".freeze

LABELS = {
  "理由" => [/\A理由[:：]/,
           "外の道具の癖で、自分のコードでは直せない物か確かめる。自分の設計の説明なら、名前と構造で表して消す。" \
           "確かめて外の道具の癖だったら、その行を一度消してから、同じ行を書き直す（2回目は通る）。"],
  "例" => [/\A例[:：]/,
          "処理の説明ではなく、出力や値の具体的な例か確かめる。説明なら、名前と構造で表して消す。" \
          "確かめて具体的な例だったら、その行を一度消してから、同じ行を書き直す（2回目は通る）。"]
}.freeze

TOOL_DIRECTIVE = %r{\A(shellcheck |eslint|prettier-ignore|biome-ignore|@ts-|@type\b|@jsx|istanbul |c8 |<reference |go:|
                     frozen_string_literal:|rubocop:|typed:|type:\ ?ignore|noqa|pylint:|pyright:|mypy:|ruff:|
                     fmt:\ ?(on|off|skip)|coding[:=])}x.freeze

HASH = ["#"].freeze
SLASH = ["//", "/*", "{/*"].freeze
DASH = ["--"].freeze
MARKERS_BY_SUFFIX = {
  ".sh" => HASH, ".bash" => HASH, ".zsh" => HASH, ".py" => HASH, ".rb" => HASH, ".rake" => HASH,
  ".js" => SLASH, ".jsx" => SLASH, ".mjs" => SLASH, ".cjs" => SLASH, ".ts" => SLASH, ".tsx" => SLASH,
  ".go" => SLASH, ".rs" => SLASH, ".swift" => SLASH,
  ".lua" => DASH
}.freeze
MARKERS_BY_INTERPRETER = {
  "sh" => HASH, "bash" => HASH, "zsh" => HASH, "python" => HASH, "python3" => HASH, "ruby" => HASH, "node" => SLASH
}.freeze
SHEBANG = "#!".freeze
BODY_START = %r{\A[#/*\- ]+}.freeze
HEAD_CHARS = 200

def main
  return puts(PURPOSE) if ARGV.include?("--help")
  hook = JSON.parse(STDIN.read.force_encoding(Encoding::UTF_8))
  path = hook.fetch("tool_input").fetch("file_path")
  before, after = before_and_after(hook)
  markers = markers_for(path) { hook.fetch("tool_name") == "Edit" ? first_line_on_disk(path) : first_line(after) }
  comments = added_lines(before, after).map { |line| [line, comment_body(line, markers)] }.select(&:last)
  session_id = hook["session_id"].to_s
  session_id = "no-session" if session_id.empty?

  findings = []
  banned = comments.reject { |_, body| labeled?(body) || TOOL_DIRECTIVE.match?(body) }.map(&:first)
  findings << [banned, "#{path} にコメントを足した:\n#{bullets(banned)}\n#{BANNED_ADVICE}"] unless banned.empty?
  LABELS.each do |name, (prefix, question)|
    labeled = comments.select { |_, body| prefix.match?(body) }.map(&:first)
    first_time = mark_questioned(session_id, path, labeled)
    next if first_time.empty?
    findings << [first_time, "#{path} に「#{name}: 」のコメントを足した:\n#{bullets(first_time)}\n#{question}"]
  end
  send_back(findings) unless findings.empty?
end

def before_and_after(hook)
  input = hook.fetch("tool_input")
  return [input.fetch("old_string"), input.fetch("new_string")] if hook.fetch("tool_name") == "Edit"
  [(hook["tool_response"] || {})["originalFile"] || "", input.fetch("content")]
end

def markers_for(path)
  suffix = suffix_of(File.basename(path))
  return MARKERS_BY_SUFFIX.fetch(suffix, []) unless suffix.empty?
  first_line = yield
  return [] unless first_line.start_with?(SHEBANG)
  interpreter = first_line[SHEBANG.size..].split.last.sub(%r{\A.*/}, "")
  MARKERS_BY_INTERPRETER.fetch(interpreter, [])
end

# 例: a.rb → .rb、a.tar.gz → .gz、a. → .、.gitconfig → ""、..rb → ""、wt → ""
def suffix_of(name)
  stem = name.sub(/\A\.+/, "")
  dot = stem.rindex(".")
  dot ? stem[dot..] : ""
end

def first_line_on_disk(path)
  return "" unless File.file?(path)
  first_line(File.read(path, encoding: "UTF-8").scrub("")[0, HEAD_CHARS])
end

def first_line(text)
  text[/\A[^\n]*/]
end

# 例: before "x\n  # a" after "# a\n# a\n  b" → ["# a", "b"]
def added_lines(before, after)
  before_counts = counts_ignoring_indent(before)
  counts_ignoring_indent(after).flat_map do |line, count|
    Array.new([count - before_counts[line], 0].max, line)
  end
end

def counts_ignoring_indent(text)
  text.split(/\r\n|\n|\r/).each_with_object(Hash.new(0)) do |line, counts|
    counts[line.gsub(/\A[[:space:]]+|[[:space:]]+\z/, "")] += 1
  end
end

def comment_body(line, markers)
  marker = markers.find { |candidate| line.start_with?(candidate) }
  return nil if marker.nil? || line.start_with?(SHEBANG)
  line[marker.size..].sub(BODY_START, "")
end

def labeled?(body)
  LABELS.values.any? { |prefix, _| prefix.match?(body) }
end

def mark_questioned(session_id, path, lines)
  file = File.join(Dir.tmpdir, "claude-comment_check", "#{session_id}.json")
  questioned = File.exist?(file) ? JSON.parse(File.read(file, encoding: "UTF-8")) : []
  first_time = lines.reject { |line| questioned.include?("#{path}\t#{line}") }
  return first_time if first_time.empty?
  FileUtils.mkdir_p(File.dirname(file))
  File.write(file, JSON.generate((questioned + first_time.map { |line| "#{path}\t#{line}" }).uniq.sort))
  first_time
end

def bullets(lines)
  lines.map { |line| "- #{line}" }.join("\n")
end

def send_back(findings)
  line_count = findings.sum { |lines, _| lines.size }
  puts JSON.generate(
    "systemMessage" => "#{HOOK_LABEL}足されたコメント #{line_count} 行を差し戻した",
    "decision" => "block",
    "reason" => HOOK_LABEL + findings.map(&:last).join("\n\n") + "\n" + FIX_FIRST
  )
end

begin
  main
rescue => e
  warn "comment_check: #{e.message}"
end
