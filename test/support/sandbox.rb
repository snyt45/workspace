require "fileutils"
require "json"
require "open3"
require "tmpdir"

class Sandbox
  DOTFILES = File.expand_path("../..", __dir__)
  GIT_IDENTITY = {
    "GIT_AUTHOR_NAME" => "t",
    "GIT_AUTHOR_EMAIL" => "t@example.com",
    "GIT_COMMITTER_NAME" => "t",
    "GIT_COMMITTER_EMAIL" => "t@example.com",
  }

  # 本物の herdr（ユーザーの画面）に届く道具。bin の先頭に、何も返さず失敗する偽物を最初から置く。
  # 試験が使うときは fake_command で置き換える。「無い」ことを確かめるときは、bin の入らない PATH を渡す
  REAL_HERDR_COMMANDS = %w[herdr-app hc]

  FAKE_TOKEN = "gh" + "p_" + "aB3dE5gH7jK9mN1pQ3sT5vW7yZ9bC1dE3fG5"

  Run = Data.define(:stdout, :stderr, :exit_code) do
    def success? = exit_code.zero?
    def output = stdout + stderr
    def json = stdout.empty? ? nil : JSON.parse(stdout)
  end

  FAKE_COMMAND = "#!#{RbConfig.ruby}\n" + <<~'RUBY'
  require "json"
  BIN = File.dirname(__FILE__)
  NAME = File.basename(__FILE__)
  CALLS_FILE = File.join(BIN, "#{NAME}.calls")
  SCRIPT = JSON.parse(File.read(File.join(BIN, "#{NAME}.json")))

  def reply_matching_the_most_leading_words(argv)
    words = argv.dup
    words.pop until words.empty? || SCRIPT["replies"].key?(words.join(" "))
    SCRIPT["replies"].fetch(words.join(" "), "")
  end

  def switch_file(switch) = File.join(BIN, "..", "switches", switch)
  def switched_on?(switch) = File.exist?(switch_file(switch))
  def switch_on(switch) = File.write(switch_file(switch), "")
  def switch_off(switch) = File.delete(switch_file(switch))
  def calls_so_far = File.readlines(CALLS_FILE).size

  File.open(CALLS_FILE, "a") { it.puts({ "argv" => ARGV, "cwd" => Dir.pwd }.to_json) }
  print reply_matching_the_most_leading_words(ARGV)
  if SCRIPT["reads_input"]
    input = STDIN.read
    File.write(File.join(BIN, "#{NAME}.input"), input)
    exit 130 unless SCRIPT["picks"]
    print input.lines.find { it.include?(SCRIPT["picks"]) }
  end
RUBY

  attr_reader :root

  def initialize
    @root = File.realpath(Dir.mktmpdir("dotfiles-test-"))
    FileUtils.mkdir_p([path("bin"), path("switches")])
    REAL_HERDR_COMMANDS.each { fake_command(it, exit_code: 1) }
  end

  def cleanup = FileUtils.rm_rf(@root)
  def path(*parts) = File.join(@root, *parts)

  def folder(*parts)
    FileUtils.mkdir_p(path(*parts))
    path(*parts)
  end

  def write(relative, text, executable: false)
    file = path(relative)
    FileUtils.mkdir_p(File.dirname(file))
    File.write(file, text)
    File.chmod(0o755, file) if executable
    file
  end

  def read(relative) = File.read(path(relative))

  def fake_command(name, replies: {}, exit_code: 0, reads_input: false, picks: nil, then_ruby: "")
    write("bin/#{name}", "#{FAKE_COMMAND}#{then_ruby}\nexit #{exit_code}\n", executable: true)
    write("bin/#{name}.json", { "replies" => replies, "reads_input" => reads_input, "picks" => picks }.to_json)
  end

  def switch_on(switch) = write("switches/#{switch}", "")
  def calls(name) = recorded_calls(name).map { it["argv"] }
  def call_folders(name) = recorded_calls(name).map { it["cwd"] }
  def input(name) = File.exist?(path("bin/#{name}.input")) ? read("bin/#{name}.input") : ""

  def git(dir, *args, env: {})
    out, err, status = Open3.capture3(GIT_IDENTITY.merge(env), "git", *args, chdir: dir)
    raise "git #{args.join(' ')} failed: #{err}" unless status.success?
    out.strip
  end

  def git_repository(*parts)
    git(folder(*parts), "init", "-q", "-b", "main")
    path(*parts)
  end

  def run_ruby(file, *args, input: nil, env: {}) = run([RbConfig.ruby, file, *args], input:, env:)

  def run(command, env: {}, chdir: @root, input: nil)
    env = GIT_IDENTITY.merge("PATH" => "#{path('bin')}:#{ENV['PATH']}").merge(env)
    out, err, status = Open3.capture3(env, *command, chdir:, stdin_data: input.to_s)
    Run.new(out, err, status.exitstatus)
  end

  private

  def recorded_calls(name)
    file = path("bin/#{name}.calls")
    File.exist?(file) ? File.readlines(file).map { JSON.parse(it) } : []
  end
end
