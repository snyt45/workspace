require "fileutils"
require "json"
require "open3"
require "tmpdir"

class FakeCommands
  Result = Struct.new(:stdout, :stderr, :status)

  FAKE = <<~'RUBY'.freeze
    #!/usr/bin/ruby
    require "json"
    folder = File.dirname(__FILE__)
    name = File.basename(__FILE__)
    File.open(File.join(folder, "#{name}.calls"), "a") { |calls| calls.puts(ARGV.to_json) }
    script = JSON.parse(File.read(File.join(folder, "#{name}.json")))
    words = ARGV.dup
    until words.empty? || script["replies"].key?(words.join(" "))
      words.pop
    end
    print script["replies"].fetch(words.join(" "), "")
    exit script["status"]
  RUBY

  attr_reader :root

  def initialize
    @root = File.realpath(Dir.mktmpdir("fake-commands"))
    @bin = File.join(@root, "bin")
    FileUtils.mkdir_p(@bin)
  end

  def remove
    FileUtils.remove_entry(@root)
  end

  def fake(name, replies: {}, status: 0)
    path = File.join(@bin, name)
    File.write(path, FAKE)
    File.chmod(0o755, path)
    File.write("#{path}.json", { "replies" => replies, "status" => status }.to_json)
  end

  def calls(name)
    path = File.join(@bin, "#{name}.calls")
    File.exist?(path) ? File.readlines(path).map { |line| JSON.parse(line) } : []
  end

  def folder(*parts)
    path = File.join(@root, *parts)
    FileUtils.mkdir_p(path)
    path
  end

  def git_repository(*parts)
    path = folder(*parts)
    system("git", "init", "-q", path, exception: true)
    path
  end

  def run(tool, *args, cwd:, env: {})
    stdout, stderr, status = Open3.capture3({ "PATH" => "#{@bin}:#{ENV['PATH']}" }.merge(env), tool, *args, chdir: cwd)
    Result.new(stdout, stderr, status.exitstatus)
  end
end
