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
  }.freeze

  Run = Struct.new(:stdout, :stderr, :exit_code) do
    def success?
      exit_code.zero?
    end

    def output
      stdout + stderr
    end

    def json
      stdout.empty? ? nil : JSON.parse(stdout)
    end
  end

FAKE_COMMAND = <<~'RUBY'.freeze
  #!/usr/bin/ruby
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

  def switch_file(switch)
    File.join(BIN, "..", "switches", switch)
  end

  def switched_on?(switch)
    File.exist?(switch_file(switch))
  end

  def switch_on(switch)
    File.write(switch_file(switch), "")
  end

  def switch_off(switch)
    File.delete(switch_file(switch))
  end

  def calls_so_far
    File.readlines(CALLS_FILE).size
  end

  File.open(CALLS_FILE, "a") { |calls| calls.puts({ "argv" => ARGV, "cwd" => Dir.pwd }.to_json) }
  print reply_matching_the_most_leading_words(ARGV)
  if SCRIPT["reads_input"]
    input = STDIN.read
    File.write(File.join(BIN, "#{NAME}.input"), input)
    exit 130 unless SCRIPT["picks"]
    print input.lines.find { |line| line.include?(SCRIPT["picks"]) }
  end
RUBY

  attr_reader :root

  def initialize
    @root = File.realpath(Dir.mktmpdir("dotfiles-test-"))
    FileUtils.mkdir_p([path("bin"), path("switches")])
  end

  def cleanup
    FileUtils.rm_rf(@root)
  end

  def path(*parts)
    File.join(@root, *parts)
  end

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

  def read(relative)
    File.read(path(relative))
  end

  def fake_command(name, replies: {}, exit_code: 0, reads_input: false, picks: nil, then_ruby: "")
    write("bin/#{name}", "#{FAKE_COMMAND}#{then_ruby}\nexit #{exit_code}\n", executable: true)
    write("bin/#{name}.json", { "replies" => replies, "reads_input" => reads_input, "picks" => picks }.to_json)
  end

  def switch_on(switch)
    write("switches/#{switch}", "")
  end

  def calls(name)
    recorded_calls(name).map { |call| call["argv"] }
  end

  def call_folders(name)
    recorded_calls(name).map { |call| call["cwd"] }
  end

  def input(name)
    File.exist?(path("bin/#{name}.input")) ? read("bin/#{name}.input") : ""
  end

  def git(dir, *args, env: {})
    out, err, status = Open3.capture3(GIT_IDENTITY.merge(env), "git", *args, chdir: dir)
    raise "git #{args.join(' ')} failed: #{err}" unless status.success?
    out.strip
  end

  def git_repository(*parts)
    git(folder(*parts), "init", "-q", "-b", "main")
    path(*parts)
  end

  def run_ruby(file, *args, input: nil, env: {})
    run(["/usr/bin/ruby", file, *args], input: input, env: env)
  end

  def run(command, env: {}, chdir: @root, input: nil)
    env = GIT_IDENTITY.merge("PATH" => "#{path('bin')}:#{ENV['PATH']}").merge(env)
    out, err, status = Open3.capture3(env, *command, chdir: chdir, stdin_data: input.to_s)
    Run.new(out, err, status.exitstatus)
  end

  private

  def recorded_calls(name)
    file = path("bin/#{name}.calls")
    File.exist?(file) ? File.readlines(file).map { |line| JSON.parse(line) } : []
  end
end
