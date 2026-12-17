#!/opt/homebrew/opt/ruby/bin/ruby
require "json"
require "open3"

USAGE = <<~TEXT
  gate_guard - Claude Code の PreToolUse hook（Bash）。gate が開いている間だけ、git commit を止め、理由を stderr に出して exit 2。
  gate が開いている印は、そのリポジトリの .git/gate.json。コミットは gate ok だけがする。
TEXT

GIT_COMMIT = /(?:^|[[:space:]&;|(])git(?:[[:space:]]+(?:-[Cc][[:space:]]+\S+|--\S+))*[[:space:]]+commit(?:[[:space:]]|$)/

def stop(reason)
  warn "【hook gate_guard】#{reason}"
  exit 2
end

def gate_file(folder)
  out, _, status = Open3.capture3("git", "rev-parse", "--absolute-git-dir", chdir: folder)
  status.success? ? File.join(out.strip, "gate.json") : nil
end

if ["-h", "--help"].include?(ARGV.first)
  puts USAGE
  exit
end

input = JSON.parse(STDIN.read)
command = input.dig("tool_input", "command").to_s
exit unless command.match?(GIT_COMMIT)

file = gate_file(input["cwd"] || Dir.pwd)
exit unless file && File.exist?(file)

name = JSON.parse(File.read(file))["name"]
stop "gate「#{name}」が開いている間は git commit しない。直したら未コミットで止め、gate check の結果を報告する。コミットはユーザーの ok の後に gate ok がする"
