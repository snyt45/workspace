#!/usr/bin/ruby
require "json"

PURPOSE = <<~TEXT
  guard_bash - Claude Code の PreToolUse hook（Bash）。本番と「反映」の操作を止める。判断はしない。
  止めたら exit 2 で、理由を stderr に出す（Claude に見える）。止める物は上から順に:

    本番を指す語（クラスタ名・アカウント ID など）を含むコマンド
    kubectl config・kubectl apply・terraform apply、--apply という引数
    brew bundle・brew upgrade と、それを呼ぶ mise のタスク（setup・packages・tools）

  本番の語は、このファイルと同じフォルダの production-words（.gitignore 済み。書き方は production-words.sample）。
  ファイルが無い・語が1つも無いときは、守りが外れたまま動かないよう、全部の Bash を止める。
TEXT

WORDS_FILE = File.join(__dir__, "production-words")
BY_USER = "はユーザーが実行する。dry run か sandbox の読み取りまで".freeze
BULK_BY_USER = "はユーザーが実行する（アプリと道具が一括で上がる）".freeze

class Stop < StandardError; end

def main
  return puts(PURPOSE) if ARGV.first == "--help"
  command = JSON.parse(STDIN.read).dig("tool_input", "command").to_s
  words = ProductionWords.read(WORDS_FILE)
  stop_everything_without(words)
  stop_production(command, words)
  stop_applying(command)
  stop_bulk_update(command)
end

def stop_everything_without(words)
  return unless words.empty?
  raise Stop, "本番の語のファイル #{WORDS_FILE} が無いか空なので、Bash を止めています。" \
              "ユーザーに、同じフォルダの production-words.sample を production-words に写し、" \
              "本番のクラスタ名と AWS アカウント ID に書き換えてもらってください"
end

def stop_production(command, words)
  word = words.find { |w| command.include?(w) }
  raise Stop, "本番（#{word}）には触らない。本番の値はユーザーが確かめる" if word
end

def stop_applying(command)
  raise Stop, "kubectl config #{BY_USER}" if CommandLine.runs?(command, %w[kubectl], %w[config])
  raise Stop, "kubectl apply #{BY_USER}" if CommandLine.runs?(command, %w[kubectl], %w[apply])
  raise Stop, "terraform apply #{BY_USER}" if CommandLine.runs?(command, %w[terraform], %w[apply])
  raise Stop, "--apply #{BY_USER}" if CommandLine.has_argument?(command, "--apply")
end

def stop_bulk_update(command)
  if CommandLine.runs?(command, %w[brew], %w[bundle upgrade])
    raise Stop, "brew bundle / brew upgrade #{BULK_BY_USER}"
  end
  if CommandLine.runs?(command, %w[mise], %w[run r], %w[setup packages tools])
    raise Stop, "mise run setup / packages / tools #{BULK_BY_USER}"
  end
end

module ProductionWords
  module_function

  def read(path)
    return [] unless File.exist?(path)
    File.readlines(path, chomp: true).reject { |line| line.strip.empty? || line.strip.start_with?("#") }
  end
end

module CommandLine
  COMMAND_START = /(?:^|[[:space:]&;|])/.freeze
  ARGUMENT_START = /(?:^|[[:space:]])/.freeze
  WORD_END = /(?:[[:space:]]|$)/.freeze

  module_function

  # 例: runs?("cd x && mise r setup", %w[mise], %w[run r], %w[setup packages tools]) → true
  # 例: runs?("kubectl-config view", %w[kubectl], %w[config]) → false
  def runs?(command, *words_in_order)
    alternatives = words_in_order.map { |words| "(?:#{words.map { |w| Regexp.escape(w) }.join('|')})" }
    command.match?(/#{COMMAND_START}#{alternatives.join('[[:space:]]+')}#{WORD_END}/)
  end

  def has_argument?(command, argument)
    command.match?(/#{ARGUMENT_START}#{Regexp.escape(argument)}#{WORD_END}/)
  end
end

begin
  main
rescue Stop => e
  warn "【hook guard_bash】#{e.message}"
  exit 2
end
