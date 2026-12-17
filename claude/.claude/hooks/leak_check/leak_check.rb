#!/opt/homebrew/opt/ruby/bin/ruby
require "digest"
require "fileutils"
require "json"
require "open3"
require "shellwords"
require "tmpdir"
require_relative "../lib/questioned"

USAGE = <<~TEXT
  leak_check - Claude Code の PreToolUse hook（Bash）。git commit・git push の前に、秘匿情報と社外秘を調べて止める。
  git commit  ステージした差分（-a のときは変えた追跡ファイル）
  git push    送るコミット（上流との差。上流が無ければ origin の既定ブランチとの差）

    秘匿情報  gitleaks に任せる。ファイル・行・種類だけ返し、値は返さない
    社外秘    リポジトリが公開のときだけ、~/.config/claude-hooks/internal-words.txt（1行1語の正規表現）で調べる
    見つけたら止める。同じセッションの同じ指摘は、1回目だけ止めて2回目は通す
    gitleaks が無い・公開か分からないときは止めずに通し、その旨を出す
TEXT

HOOK_LABEL = "【hook leak_check】"
WORDS_DIR = ENV.fetch("CLAUDE_HOOKS_DIR") { File.join(Dir.home, ".config", "claude-hooks") }
WORDS_FILE = File.join(WORDS_DIR, "internal-words.txt")
VISIBILITY_TTL = 600
EXTRA_PATH = [File.join(Dir.home, ".local/share/mise/shims"), "/opt/homebrew/bin"].join(":")

Action = Data.define(:kind, :dir, :all)
Finding = Data.define(:kind, :key, :text)
AddedLine = Data.define(:file, :number, :text)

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
  range = action.kind == :push ? push_range(root) : nil
  if action.kind == :push && range.nil?
    notes << "push の比べる先（上流・既定ブランチ）が見つからないので、調べずに通した"
    return []
  end
  secret_findings(action, root, range, notes) + word_findings(action, root, range, notes)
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

def secret_findings(action, root, range, notes)
  files = action.all ? changed_files(root) : [nil]
  files.flat_map do |file|
    args = if file then ["dir", file]
           elsif action.kind == :commit then ["git", "--staged"]
           else ["git", "--log-opts", range]
           end
    run_gitleaks(args, root, notes)
  end
end

def changed_files(root)
  out, = Open3.capture3("git", "-C", root, "diff", "HEAD", "--name-only", "--diff-filter=AM")
  out.lines(chomp: true).map { File.join(root, it) }.select { File.file?(it) }
end

def run_gitleaks(args, root, notes)
  Dir.mktmpdir("leak_check") do |tmp|
    report = File.join(tmp, "report.json")
    flags = ["--redact", "--no-banner", "--no-color", "-l", "error", "--exit-code", "1", "-f", "json", "-r", report]
    _, err, status = Open3.capture3("gitleaks", args.first, *flags, *args.drop(1), chdir: root)
    case status.exitstatus
    when 0 then []
    when 1 then JSON.parse(File.read(report)).map { leak_finding(it, root) }
    else
      notes << "gitleaks が失敗したので、秘匿情報は調べずに通した（#{err.lines.last.to_s.strip}）"
      []
    end
  end
rescue Errno::ENOENT
  notes << "gitleaks が入っていないので、秘匿情報は調べずに通した（mise use -g gitleaks）"
  []
end

def leak_finding(leak, root)
  file = leak["File"].to_s.delete_prefix("#{root}/")
  Finding.new(:secret, "secret\t#{leak['Fingerprint']}", "- #{file}:#{leak['StartLine']}（#{leak['RuleID']}）")
end

def word_findings(action, root, range, notes)
  patterns = internal_patterns
  return [] if patterns.empty?
  visibility = visibility_of(root)
  if visibility.nil?
    notes << "リポジトリが公開か分からないので、社外秘の語は調べずに通した"
    return []
  end
  return [] unless visibility == "PUBLIC"
  lines = added_lines(action, root, range)
  patterns.flat_map { |pattern| lines.filter_map { word_finding(pattern, it) } }
end

def internal_patterns
  return [] unless File.file?(WORDS_FILE)
  File.readlines(WORDS_FILE, chomp: true, encoding: "UTF-8").map(&:strip)
      .reject { it.empty? || it.start_with?("#") }.map { Regexp.new(it) }
end

def added_lines(action, root, range)
  diff_args = action.kind == :push ? [range] : (action.all ? ["HEAD"] : ["--cached"])
  diff, = Open3.capture3("git", "-C", root, "diff", "--no-color", "-U0", *diff_args)
  file = nil
  number = 0
  diff.force_encoding(Encoding::UTF_8).scrub.lines(chomp: true).filter_map do |line|
    case line
    when %r{\A\+\+\+ b/(.*)}
      file = Regexp.last_match(1)
      nil
    when /\A@@ -\S+ \+(\d+)/
      number = Regexp.last_match(1).to_i - 1
      nil
    when /\A\+/
      number += 1
      AddedLine.new(file, number, line[1..])
    end
  end
end

def word_finding(pattern, added)
  return nil unless pattern.match?(added.text)
  key = "word\t#{added.file}\t#{added.number}\t#{pattern.source}"
  Finding.new(:word, key, "- #{added.file}:#{added.number}（社内の語 /#{pattern.source}/）")
end

def visibility_of(root)
  cache = File.join(Dir.tmpdir, "claude-leak_check", "visibility-#{Digest::SHA1.hexdigest(root)}.json")
  if File.exist?(cache) && Time.now - File.mtime(cache) < VISIBILITY_TTL
    return JSON.parse(File.read(cache))["visibility"]
  end
  out, _, status = Open3.capture3("gh", "repo", "view", "--json", "visibility", chdir: root)
  return nil unless status.success?
  visibility = JSON.parse(out)["visibility"]
  FileUtils.mkdir_p(File.dirname(cache))
  File.write(cache, JSON.generate("visibility" => visibility))
  visibility
rescue Errno::ENOENT, JSON::ParserError
  nil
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
