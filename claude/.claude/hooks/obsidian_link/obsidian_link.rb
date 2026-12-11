#!/usr/bin/ruby
require "json"

PURPOSE = <<~TEXT
  obsidian_link - Claude Code の PostToolUse hook（Write）。vault に .md を新しく作ったら Obsidian で開き、
  開き直すコマンド（! obs "<ファイル>"）を応答の最後に載せさせる。既存のファイルの上書きでは何もしない。
TEXT

VAULT = File.expand_path("~/Library/Mobile Documents/iCloud~md~obsidian/Documents/my-vault")
OBS = File.expand_path("~/bin/obs")

def main
  return puts(PURPOSE) if ARGV.first == "--help"
  hook = JSON.parse(STDIN.read)
  file = hook.dig("tool_input", "file_path").to_s
  return unless new_vault_note?(file, hook.dig("tool_response", "type"))
  system(OBS, file, out: File::NULL, err: File::NULL)
  ask_to_show_reopen_command(%(! obs "#{file}"))
end

def new_vault_note?(file, write_type)
  file.start_with?("#{VAULT}/") && file.end_with?(".md") && write_type == "create"
end

def ask_to_show_reopen_command(command)
  context = "Obsidian のノートを作り、Obsidian で開いた。応答の最後に、開き直すためのこの1行をコードとしてそのまま載せる: `#{command}`"
  puts JSON.generate("hookSpecificOutput" => { "hookEventName" => "PostToolUse", "additionalContext" => context })
end

begin
  main
rescue StandardError => e
  warn "obsidian_link: #{e.message}"
end
