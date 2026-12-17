#!/opt/homebrew/opt/ruby/bin/ruby
require "json"
require "open3"
require "shellwords"
require_relative "../lib/questioned"

USAGE = <<~TEXT
  leak_check - Claude Code の PreToolUse hook（Bash）。git commit・git push の前に、leak-scan で秘匿情報と社外秘を調べて止める。
  git commit  ステージした差分（-a のときは変えた追跡ファイル）
  git push    送るコミット（上流との差。上流が無ければ origin の既定ブランチとの差）

    調べ方（gitleaks・社内の語・公開かどうか）は leak-scan が持つ。この hook は、Claude の形に直すだけ
    見つけたら止める。同じセッションの同じ指摘は、1回目だけ止めて2回目は通す
    leak-scan が調べなかった理由（gitleaks が無い・公開か分からない）は、止めずに通して、その旨を出す
TEXT

HOOK_LABEL = "【hook leak_check】"
SCAN = "leak-scan"
EXTRA_PATH = File.join(Dir.home, "bin")

Action = Data.define(:kind, :dir, :all)
Finding = Data.define(:kind, :key, :text)

def main
  return puts(USAGE) if ["-h", "--help"].include?(ARGV.first)
  ENV["PATH"] = [ENV["PATH"], EXTRA_PATH].compact.join(":")
  hook = JSON.parse(STDIN.read.force_encoding(Encoding::UTF_8))
  actions = git_actions(hook.dig("tool_input", "command").to_s, hook["cwd"] || Dir.pwd)
  return if actions.empty?
  notes = []
  findings = actions.flat_map { check(it, notes) }
  return say(notes) if findings.empty?
  fresh = Questioned.first_time("leak_check", session_id(hook), findings.map(&:key))
  return say(notes) if fresh.empty?
  block(findings, notes)
end

def session_id(hook) = hook["session_id"].to_s.empty? ? "no-session" : hook["session_id"].to_s

# 例: "cd a && git -C b commit -am x; git push" → [commit(a/b, all), push(a)]
def git_actions(command, start_dir)
  dir = start_dir
  command.split(/&&|\|\||;|\||\n/).filter_map do |segment|
    tokens = words_of(segment)
    tokens.shift while tokens.first&.match?(/\A\w+=/)
    if tokens.first == "cd" && tokens[1]
      dir = File.expand_path(tokens[1], dir)
      next nil
    end
    action_of(tokens, dir)
  end.uniq
end

def words_of(segment)
  Shellwords.split(segment)
rescue ArgumentError
  []
end

def action_of(tokens, dir)
  return nil unless tokens.shift == "git"
  until tokens.empty?
    token = tokens.shift
    case token
    when "-C" then dir = File.expand_path(tokens.shift.to_s, dir)
    when "-c", "--git-dir", "--work-tree", "--namespace" then tokens.shift
    when /\A-/ then next
    else return subcommand_action(token, tokens, dir)
    end
  end
  nil
end

def subcommand_action(subcommand, args, dir)
  case subcommand
  when "commit" then Action.new(:commit, dir, args.any? { it == "--all" || it.match?(/\A-[a-zA-Z]*a/) })
  when "push" then Action.new(:push, dir, false)
  end
end

def check(action, notes)
  return [] unless File.directory?(action.dir)
  root, _, status = Open3.capture3("git", "-C", action.dir, "rev-parse", "--show-toplevel")
  return [] unless status.success?
  root = root.strip
  scan_args = action.kind == :push ? push_scan_args(root, notes) : [action.all ? "tracked" : "staged"]
  scan_args ? scan(scan_args, root, notes) : []
end

def push_scan_args(root, notes)
  range = push_range(root)
  return ["range", range] if range
  notes << "push の比べる先（上流・既定ブランチ）が見つからないので、調べずに通した"
  nil
end

def push_range(root)
  upstream, _, status = Open3.capture3("git", "-C", root, "rev-parse", "--abbrev-ref", "@{upstream}")
  return "#{upstream.strip}..HEAD" if status.success?
  ["origin/HEAD", "origin/main", "origin/master", "main", "master"].each do |base|
    _, _, ok = Open3.capture3("git", "-C", root, "rev-parse", "--verify", "--quiet", base)
    return "#{base}..HEAD" if ok.success?
  end
  nil
end

def scan(scan_args, root, notes)
  out, err, = Open3.capture3(SCAN, *scan_args, chdir: root)
  notes.concat(err.lines(chomp: true).reject(&:empty?))
  out.lines.map { JSON.parse(it) }.map { Finding.new(it["kind"].to_sym, it["key"], "- #{it['text']}") }
rescue Errno::ENOENT
  notes << "leak-scan が入っていないので、調べずに通した（mise run link）"
  []
end

def say(notes)
  return if notes.empty?
  puts JSON.generate("systemMessage" => "#{HOOK_LABEL}#{notes.join(' / ')}")
end

def block(findings, notes)
  secrets, words = findings.partition { it.kind == :secret }
  parts = []
  unless secrets.empty?
    parts << "秘匿情報らしい物がある（値は出さない）:\n#{secrets.map(&:text).join("\n")}\n" \
             "ステージから外し、値は環境変数や .gitignore 済みのファイルに移す。本物の鍵なら失効して作り直す。"
  end
  unless words.empty?
    parts << "公開リポジトリに社内の語がある:\n#{words.map(&:text).join("\n")}\n一般的な言い方に直すか、コミットから外す。"
  end
  puts JSON.generate(
    "systemMessage" => "#{HOOK_LABEL}#{findings.size} 件を止めた",
    "hookSpecificOutput" => {
      "hookEventName" => "PreToolUse",
      "permissionDecision" => "deny",
      "permissionDecisionReason" =>
        "#{HOOK_LABEL}#{parts.join("\n\n")}\n誤検知だと確かめたら、同じ操作をもう一度打つ（2回目は通る）。"
    }
  )
end

begin
  main
rescue => e
  warn "leak_check: #{e.message}"
  exit 1
end
