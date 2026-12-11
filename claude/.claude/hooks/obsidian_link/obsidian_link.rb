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

hook = JSON.parse(STDIN.read, symbolize_names: true) rescue abort("obsidian_link: the input is not JSON")
exit unless hook in { tool_input: { file_path: String => file }, tool_response: { type: "create" } }
exit unless file.start_with?("#{VAULT}/") && file.end_with?(".md")

system(File.expand_path("~/bin/obs"), file, out: File::NULL, err: File::NULL)
reopen = %(! obs "#{file}")
context = "Obsidian のノートを作り、Obsidian で開いた。応答の最後に、開き直すためのこの1行をコードとしてそのまま載せる: `#{reopen}`"
puts JSON.generate("hookSpecificOutput" => { "hookEventName" => "PostToolUse", "additionalContext" => context })
