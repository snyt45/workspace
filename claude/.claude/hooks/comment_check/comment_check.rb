#!/opt/homebrew/opt/ruby/bin/ruby
require "fileutils"
require "json"
require "tmpdir"

USAGE = <<~TEXT
  comment_check - Claude Code の PostToolUse hook（Edit|Write）。編集で足された行のコメントを差し戻す。
  stdin の JSON から、編集で足された行を見る。コメントがあれば
  {"systemMessage", "decision": "block", "reason"} を出し、Claude に消させる。

    「理由:」「例:」で始まるコメント  同じセッションの同じファイルの同じ行につき、1回目だけ差し戻す
    shebang と道具への指示            通す（eslint、rubocop:、noqa など）
TEXT

HOOK_LABEL = "【hook comment_check】"
BANNED_ADVICE = "回避策を説明するコメントなら、コメントを名前に移さず、回避策そのものをファーストプリンシプルで直す（要らなければ消す）。" \
                "ほかは、消すか、名前と構造で表す。" \
                "「理由: 」で残してよいのは、外の道具の癖のように自分のコードでは直せない物だけ（出力の例は「例: 」）。"
FIX_FIRST = "直す前に「（hook comment_check の指摘で直す）」と1行書く。"

Label = Data.define(:name, :prefix, :question)
Comment = Data.define(:line, :body)
Finding = Data.define(:lines, :message)

LABELS = [
  Label.new("理由", /\A理由[:：]/,
            "外の道具の癖で、自分のコードでは直せない物か確かめる。自分の設計の説明なら、名前と構造で表して消す。" \
            "確かめて外の道具の癖だったら、その行を一度消してから、同じ行を書き直す（2回目は通る）。"),
  Label.new("例", /\A例[:：]/,
            "処理の説明ではなく、出力や値の具体的な例か確かめる。説明なら、名前と構造で表して消す。" \
            "確かめて具体的な例だったら、その行を一度消してから、同じ行を書き直す（2回目は通る）。")
]

TOOL_DIRECTIVE = %r{\A(shellcheck |eslint|prettier-ignore|biome-ignore|@ts-|@type\b|@jsx|istanbul |c8 |<reference |go:|
                     frozen_string_literal:|rubocop:|typed:|type:\ ?ignore|noqa|pylint:|pyright:|mypy:|ruff:|
                     fmt:\ ?(on|off|skip)|coding[:=])}x

HASH = ["#"]
SLASH = ["//", "/*", "{/*"]
DASH = ["--"]
MARKERS_BY_SUFFIX = {
  ".sh" => HASH, ".bash" => HASH, ".zsh" => HASH, ".py" => HASH, ".rb" => HASH, ".rake" => HASH,
  ".js" => SLASH, ".jsx" => SLASH, ".mjs" => SLASH, ".cjs" => SLASH, ".ts" => SLASH, ".tsx" => SLASH,
  ".go" => SLASH, ".rs" => SLASH, ".swift" => SLASH,
  ".lua" => DASH
}
MARKERS_BY_INTERPRETER = {
  "sh" => HASH, "bash" => HASH, "zsh" => HASH, "python" => HASH, "python3" => HASH, "ruby" => HASH, "node" => SLASH
}
SHEBANG = "#!"
BODY_START = %r{\A[#/*\- ]+}

Change = Data.define(:path, :session_id, :before, :after, :first_line)

def main
  return puts(USAGE) if ["-h", "--help"].include?(ARGV.first)
  change = change_from(JSON.parse(STDIN.read.force_encoding(Encoding::UTF_8), symbolize_names: true))
  comments = added_comments(change.before, change.after, markers_for(change.path, change.first_line))
  findings = [banned_finding(change.path, comments), *labeled_findings(change.path, comments, change.session_id)].compact
  send_back(findings) unless findings.empty?
end

def change_from(hook)
  session_id = hook[:session_id].to_s.empty? ? "no-session" : hook[:session_id].to_s
  case hook
  in { tool_name: "Edit", tool_input: { file_path:, old_string:, new_string: } }
    Change.new(path: file_path, session_id:, before: old_string, after: new_string, first_line: first_line_on_disk(file_path))
  in { tool_input: { file_path:, content: } }
    original = hook.dig(:tool_response, :originalFile) || ""
    Change.new(path: file_path, session_id:, before: original, after: content, first_line: first_line(content))
  end
end

def banned_finding(path, comments)
  lines = comments.reject { labeled?(it.body) || TOOL_DIRECTIVE.match?(it.body) }.map(&:line)
  return nil if lines.empty?
  Finding.new(lines, "#{path} にコメントを足した:\n#{bullets(lines)}\n#{BANNED_ADVICE}")
end

def labeled_findings(path, comments, session_id)
  LABELS.map do |label|
    labeled = comments.select { label.prefix.match?(it.body) }.map(&:line)
    first_time = mark_questioned(session_id, path, labeled)
    next nil if first_time.empty?
    Finding.new(first_time, "#{path} に「#{label.name}: 」のコメントを足した:\n#{bullets(first_time)}\n#{label.question}")
  end
end

def markers_for(path, first_line)
  suffix = suffix_of(File.basename(path))
  return MARKERS_BY_SUFFIX.fetch(suffix, []) unless suffix.empty?
  return [] unless first_line.start_with?(SHEBANG)
  interpreter = first_line[SHEBANG.size..].split.last.to_s.sub(%r{\A.*/}, "")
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
  first_line(File.open(path, encoding: "UTF-8", &:gets).to_s.scrub(""))
end

def first_line(text) = text[/\A[^\n]*/]

def added_comments(before, after, markers)
  added_lines(before, after).map { Comment.new(it, comment_body(it, markers)) }.select(&:body)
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
  marker = markers.find { line.start_with?(it) }
  return nil if marker.nil? || line.start_with?(SHEBANG)
  line[marker.size..].sub(BODY_START, "")
end

def labeled?(body) = LABELS.any? { it.prefix.match?(body) }

def mark_questioned(session_id, path, lines)
  file = File.join(Dir.tmpdir, "claude-comment_check", "#{session_id}.json")
  questioned = File.exist?(file) ? JSON.parse(File.read(file, encoding: "UTF-8")) : []
  first_time = lines.reject { questioned.include?("#{path}\t#{it}") }
  return first_time if first_time.empty?
  FileUtils.mkdir_p(File.dirname(file))
  File.write(file, JSON.generate((questioned + first_time.map { "#{path}\t#{it}" }).uniq.sort))
  first_time
end

def bullets(lines) = lines.map { "- #{it}" }.join("\n")

def send_back(findings)
  puts JSON.generate(
    "systemMessage" => "#{HOOK_LABEL}足されたコメント #{findings.sum { it.lines.size }} 行を差し戻した",
    "decision" => "block",
    "reason" => HOOK_LABEL + findings.map(&:message).join("\n\n") + "\n" + FIX_FIRST
  )
end

begin
  main
rescue => e
  warn "comment_check: #{e.message}"
  exit 1
end
