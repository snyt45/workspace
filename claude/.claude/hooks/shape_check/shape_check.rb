#!/opt/homebrew/opt/ruby/bin/ruby
require "json"
require_relative "shapes"
require_relative "../lib/questioned"

HOOK_LABEL = "【hook shape_check】"
CANNOT_FIX = "確かめて直せない物なら、同じ編集をもう一度する（2回目は通る）。"
FIX_FIRST = "直す前に「（hook shape_check の指摘で直す）」と1行書く。"

Limit = Data.define(:measure, :label, :most, :advice)

LIMITS = [
  Limit.new(:lines, "行数", 20, "長い関数は、名前の付く段に分ける。"),
  Limit.new(:depth, "入れ子の深さ", 3, "深い入れ子は、先に返すか、内側を名前の付く関数に出す。"),
  Limit.new(:positional, "位置で並ぶ引数", 3, "位置で並ぶ引数が多いなら、キーワード引数にするか、組（Data）にまとめる。")
]

USAGE = <<~TEXT
  shape_check - Claude Code の PostToolUse hook（Edit|Write）。編集で上限を超えた関数を差し戻す。
  編集の前と後のファイルを shapes.rb で数え、上限を新しく超えた関数か、超えたうえで悪くなった関数があれば
  {"systemMessage", "decision": "block", "reason"} を出し、Claude に直させる。

    上限  #{LIMITS.map { "#{it.label} #{it.most}" }.join("・")}（それぞれ、この数までは通す）
    言語  shapes.rb の LANGUAGES にある物だけ。ほかのファイルは見ない（TSX は JSX の行を行数に数えない）
    逃げ道  同じセッションの同じファイルの同じ関数の同じ物差しにつき、1回目だけ差し戻す。直せない時は同じ編集をもう一度する
TEXT

Change = Data.define(:path, :session_id, :before, :after)
Excess = Data.define(:shape, :limit) do
  def value = shape.public_send(limit.measure)
  def key = [shape.name, limit.measure]
  def to_s = "- #{shape.name}（#{shape.line} 行目）: #{limit.label} #{value}（上限 #{limit.most}）"
end

def main
  return puts(USAGE) if ["-h", "--help"].include?(ARGV.first)
  change = change_from(JSON.parse(STDIN.read.force_encoding(Encoding::UTF_8), symbolize_names: true))
  return unless change
  after = Shapes.of(change.path, change.after) or return
  worse = first_time(change, worsened(Shapes.of(change.path, change.before), after))
  send_back(change.path, worse) unless worse.empty?
end

def change_from(hook)
  session_id = hook[:session_id].to_s.empty? ? "no-session" : hook[:session_id].to_s
  case hook
  in { tool_name: "Edit", tool_input: { file_path:, old_string:, new_string: } }
    return nil unless File.file?(file_path)
    after = File.read(file_path, encoding: "UTF-8").scrub("")
    before = hook.dig(:tool_input, :replace_all) ? after.gsub(new_string, old_string) : after.sub(new_string, old_string)
    Change.new(path: file_path, session_id:, before: new_string.empty? ? after : before, after:)
  in { tool_input: { file_path:, content: } }
    Change.new(path: file_path, session_id:, before: hook.dig(:tool_response, :originalFile) || "", after: content)
  end
end

def excesses(shapes) = shapes.flat_map { |shape| LIMITS.select { shape.public_send(it.measure) > it.most }.map { Excess.new(shape, it) } }

def worsened(before_shapes, after_shapes)
  unused = excesses(before_shapes).group_by(&:key).transform_values { it.map(&:value) }
  excesses(after_shapes).reject do |excess|
    values = unused.fetch(excess.key, [])
    kept = values.index { it >= excess.value }
    values.delete_at(kept) if kept
  end
end

def first_time(change, excesses)
  keys = excesses.to_h { ["#{change.path}\t#{it.key.join("\t")}", it] }
  Questioned.first_time("shape_check", change.session_id, keys.keys).map { keys.fetch(it) }
end

def send_back(path, excesses)
  advice = excesses.map(&:limit).uniq.map(&:advice).join
  puts JSON.generate(
    "systemMessage" => "#{HOOK_LABEL}上限を超えた関数 #{excesses.map(&:shape).uniq.size} 個を差し戻した",
    "decision" => "block",
    "reason" => "#{HOOK_LABEL}#{path} の関数が上限を超えた:\n#{excesses.join("\n")}\n#{advice}\n#{CANNOT_FIX}#{FIX_FIRST}"
  )
end

begin
  main
rescue => e
  warn "shape_check: #{e.message}"
  exit 1
end
