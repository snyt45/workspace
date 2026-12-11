#!/opt/homebrew/opt/ruby/bin/ruby
require "json"

USAGE = <<~TEXT
  guard_bash - Claude Code の PreToolUse hook（Bash）。本番と「反映」の操作を止め、理由を stderr に出して exit 2。
  本番の語は同じフォルダの production-words（書き方は production-words.sample）。無い・空なら全部の Bash を止める。
TEXT

WORDS_FILE = File.join(__dir__, "production-words")
BY_USER = "はユーザーが実行する。dry run か sandbox の読み取りまで".freeze
BULK_BY_USER = "はユーザーが実行する（アプリと道具が一括で上がる）".freeze
COMMAND_START = "(?:^|[[:space:]&;|])".freeze
WORD_END = "(?:[[:space:]]|$)".freeze

def stop(reason)
  warn "【hook guard_bash】#{reason}"
  exit 2
end

def runs?(command, words)
  command.match?(/#{COMMAND_START}#{words}#{WORD_END}/)
end

if ["-h", "--help"].include?(ARGV.first)
  puts USAGE
  exit
end

command = JSON.parse(STDIN.read).dig("tool_input", "command").to_s
lines = File.exist?(WORDS_FILE) ? File.readlines(WORDS_FILE, chomp: true).map(&:strip) : []
words = lines.reject { |line| line.empty? || line.start_with?("#") }

if words.empty?
  stop "本番の語のファイル #{WORDS_FILE} が無いか空なので、Bash を止めています。" \
       "ユーザーに、同じフォルダの production-words.sample を production-words に写し、" \
       "本番のクラスタ名と AWS アカウント ID に書き換えてもらってください"
end
word = words.find { |w| command.include?(w) }
stop "本番（#{word}）には触らない。本番の値はユーザーが確かめる" if word

stop "kubectl config #{BY_USER}" if runs?(command, "kubectl[[:space:]]+config")
stop "kubectl apply #{BY_USER}" if runs?(command, "kubectl[[:space:]]+apply")
stop "terraform apply #{BY_USER}" if runs?(command, "terraform[[:space:]]+apply")
stop "--apply #{BY_USER}" if command.match?(/(?:^|[[:space:]])--apply#{WORD_END}/)

stop "brew bundle / brew upgrade #{BULK_BY_USER}" if runs?(command, "brew[[:space:]]+(?:bundle|upgrade)")
stop "mise run setup / packages / tools #{BULK_BY_USER}" if runs?(command, "mise[[:space:]]+(?:run|r)[[:space:]]+(?:setup|packages|tools)")
