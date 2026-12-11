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

Label = Struct.new(:name, :prefix, :question)

LABELS = [
  Label.new("理由", /\A理由[:：]/,
            "外の道具の癖で、自分のコードでは直せない物か確かめる。自分の設計の説明なら、名前と構造で表して消す。" \
            "確かめて外の道具の癖だったら、その行を一度消してから、同じ行を書き直す（2回目は通る）。"),
  Label.new("例", /\A例[:：]/,
            "処理の説明ではなく、出力や値の具体的な例か確かめる。説明なら、名前と構造で表して消す。" \
            "確かめて具体的な例だったら、その行を一度消してから、同じ行を書き直す（2回目は通る）。")
].freeze

def main
  return puts(PURPOSE) if ARGV.include?("--help")
  hook = read_hook
  change = Change.from_hook(hook)
  session_id = session_of(hook)
  labeled = LABELS.map { |label| first_time_labeled(label, change, session_id) }
  findings = [banned_comments(change), *labeled].compact
  send_back(findings) unless findings.empty?
end

def banned_comments(change)
  comments = change.added_comments.reject do |comment|
    LABELS.any? { |label| comment.labeled?(label) } || comment.tool_directive?
  end
  return nil if comments.empty?
  Finding.new(comments, "#{change.path} にコメントを足した:\n#{bullets(comments)}\n#{BANNED_ADVICE}")
end

def first_time_labeled(label, change, session_id)
  labeled = change.added_comments.select { |comment| comment.labeled?(label) }
  comments = Record.mark_questioned(session_id, change.path, labeled)
  return nil if comments.empty?
  Finding.new(comments, "#{change.path} に「#{label.name}: 」のコメントを足した:\n#{bullets(comments)}\n#{label.question}")
end

def bullets(comments)
  comments.map { |comment| "- #{comment.line}" }.join("\n")
end

def session_of(hook)
  id = hook["session_id"].to_s
  id.empty? ? "no-session" : id
end

def send_back(findings)
  line_count = findings.sum { |finding| finding.comments.size }
  print_json(
    "systemMessage" => "#{HOOK_LABEL}足されたコメント #{line_count} 行を差し戻した",
    "decision" => "block",
    "reason" => HOOK_LABEL + findings.map(&:text).join("\n\n") + "\n" + FIX_FIRST
  )
end

Finding = Struct.new(:comments, :text)

class Comment
  TOOL_DIRECTIVE = %r{\A(shellcheck |eslint|prettier-ignore|biome-ignore|@ts-|@type\b|@jsx|istanbul |c8 |<reference |go:|
                       frozen_string_literal:|rubocop:|typed:|type:\ ?ignore|noqa|pylint:|pyright:|mypy:|ruff:|
                       fmt:\ ?(on|off|skip)|coding[:=])}x.freeze

  attr_reader :line

  def initialize(line, body)
    @line = line
    @body = body
  end

  def labeled?(label)
    label.prefix.match?(@body)
  end

  def tool_directive?
    TOOL_DIRECTIVE.match?(@body)
  end
end

class Change
  LINE_BREAK = /\r\n|\n|\r/.freeze
  SPACE_AT_EDGES = /\A[[:space:]]+|[[:space:]]+\z/.freeze
  HEAD_CHARS = 200

  attr_reader :path

  def self.from_hook(hook)
    input = hook.fetch("tool_input")
    return from_edit(input) if hook.fetch("tool_name") == "Edit"
    from_write(input, hook["tool_response"] || {})
  end

  def self.from_edit(input)
    path = input.fetch("file_path")
    syntax = CommentSyntax.of(path) { first_line_on_disk(path) }
    new(path, input.fetch("old_string"), input.fetch("new_string"), syntax)
  end

  def self.from_write(input, response)
    path = input.fetch("file_path")
    after = input.fetch("content")
    new(path, response["originalFile"] || "", after, CommentSyntax.of(path) { first_line(after) })
  end

  def self.first_line_on_disk(path)
    return "" unless File.file?(path)
    first_line(File.read(path, encoding: "UTF-8").scrub("")[0, HEAD_CHARS])
  end

  def self.first_line(text)
    text[/\A[^\n]*/]
  end

  def initialize(path, before, after, syntax)
    @path = path
    @before = before
    @after = after
    @syntax = syntax
  end

  def added_comments
    added_lines_ignoring_indent.map { |line| @syntax.comment(line) }.compact
  end

  private

  # 例: before "x\n  # a" after "# a\n# a\n  b" → ["# a", "b"]
  def added_lines_ignoring_indent
    before = counts_ignoring_indent(@before)
    counts_ignoring_indent(@after).flat_map do |line, count|
      times_added = count - before[line]
      Array.new([times_added, 0].max, line)
    end
  end

  def counts_ignoring_indent(text)
    text.split(LINE_BREAK).each_with_object(Hash.new(0)) { |line, counts| counts[line.gsub(SPACE_AT_EDGES, "")] += 1 }
  end
end

class CommentSyntax
  HASH = ["#"].freeze
  SLASH = ["//", "/*", "{/*"].freeze
  DASH = ["--"].freeze
  BY_SUFFIX = {
    ".sh" => HASH, ".bash" => HASH, ".zsh" => HASH, ".py" => HASH, ".rb" => HASH, ".rake" => HASH,
    ".js" => SLASH, ".jsx" => SLASH, ".mjs" => SLASH, ".cjs" => SLASH, ".ts" => SLASH, ".tsx" => SLASH,
    ".go" => SLASH, ".rs" => SLASH, ".swift" => SLASH,
    ".lua" => DASH
  }.freeze
  BY_INTERPRETER = {
    "sh" => HASH, "bash" => HASH, "zsh" => HASH, "python" => HASH, "python3" => HASH, "ruby" => HASH, "node" => SLASH
  }.freeze
  SHEBANG = "#!".freeze
  BODY_START = %r{\A[#/*\- ]+}.freeze

  def self.of(path)
    suffix = suffix_of(File.basename(path))
    return new(BY_SUFFIX.fetch(suffix, [])) unless suffix.empty?
    by_shebang(yield)
  end

  # 例: a.rb → .rb、a.tar.gz → .gz、a. → .、.gitconfig → ""、..rb → ""、wt → ""
  def self.suffix_of(name)
    stem = name.sub(/\A\.+/, "")
    dot = stem.rindex(".")
    dot ? stem[dot..] : ""
  end

  # 例: "#!/usr/bin/env zsh" → HASH、"#!/usr/local/bin/node" → SLASH
  def self.by_shebang(first_line)
    return new([]) unless first_line.start_with?(SHEBANG)
    interpreter = first_line[SHEBANG.size..].split.last.sub(%r{\A.*/}, "")
    new(BY_INTERPRETER.fetch(interpreter, []))
  end

  def initialize(markers)
    @markers = markers
  end

  def comment(line)
    marker = @markers.find { |candidate| line.start_with?(candidate) }
    return nil if marker.nil? || line.start_with?(SHEBANG)
    Comment.new(line, line[marker.size..].sub(BODY_START, ""))
  end
end

module Record
  module_function

  def mark_questioned(session_id, path, comments)
    file = File.join(Dir.tmpdir, "claude-comment_check", "#{session_id}.json")
    questioned = File.exist?(file) ? JSON.parse(File.read(file, encoding: "UTF-8")) : []
    first_time = comments.reject { |comment| questioned.include?(key(path, comment)) }
    write(file, questioned + first_time.map { |comment| key(path, comment) }) unless first_time.empty?
    first_time
  end

  def write(file, keys)
    FileUtils.mkdir_p(File.dirname(file))
    File.write(file, JSON.generate(keys.uniq.sort))
  end

  def key(path, comment)
    "#{path}\t#{comment.line}"
  end
end

def read_hook
  JSON.parse(STDIN.read.force_encoding(Encoding::UTF_8))
end

def print_json(object)
  puts JSON.generate(object)
end

begin
  main
rescue => e
  warn "comment_check: #{e.message}"
end
