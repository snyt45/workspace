#!/opt/homebrew/opt/ruby/bin/ruby
require "json"

USAGE = <<~TEXT
  obsidian_link - Claude Code の PostToolUse hook（Write）。vault に .md を新しく作ったら Obsidian で開き、
  開き直すコマンド（! obs "<ファイル>"）を応答の最後に載せさせる。既存のファイルの上書きでは何もしない。
TEXT

VAULT = File.expand_path("~/Library/Mobile Documents/iCloud~md~obsidian/Documents/my-vault")

if ["-h", "--help"].include?(ARGV.first)
  puts USAGE
  exit
end

hook = JSON.parse(STDIN.read) rescue abort("obsidian_link: the input is not JSON")
file = hook.dig("tool_input", "file_path").to_s
exit unless file.start_with?("#{VAULT}/") && file.end_with?(".md") && hook.dig("tool_response", "type") == "create"

system(File.expand_path("~/bin/obs"), file, out: File::NULL, err: File::NULL)
reopen = %(! obs "#{file}")
context = "Obsidian のノートを作り、Obsidian で開いた。応答の最後に、開き直すためのこの1行をコードとしてそのまま載せる: `#{reopen}`"
puts JSON.generate("hookSpecificOutput" => { "hookEventName" => "PostToolUse", "additionalContext" => context })
