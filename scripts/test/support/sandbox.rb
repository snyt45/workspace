require "fileutils"
require "open3"
require "tmpdir"

class Sandbox
  GIT_IDENTITY = {
    "GIT_AUTHOR_NAME" => "t",
    "GIT_AUTHOR_EMAIL" => "t@example.com",
    "GIT_COMMITTER_NAME" => "t",
    "GIT_COMMITTER_EMAIL" => "t@example.com",
  }.freeze

  Run = Struct.new(:stdout, :stderr, :status) do
    def success?
      status.success?
    end

    def exit_code
      status.exitstatus
    end

    def output
      stdout + stderr
    end
  end

  attr_reader :root

  def initialize
    @root = File.realpath(Dir.mktmpdir("dotfiles-test-"))
  end

  def cleanup
    FileUtils.rm_rf(@root)
  end

  def path(*parts)
    File.join(@root, *parts)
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

  def fake_command(relative, body)
    write(relative, "#!/bin/sh\n#{body}\n", executable: true)
  end

  def git(dir, *args, env: {})
    out, err, status = Open3.capture3(GIT_IDENTITY.merge(env), "git", *args, chdir: dir)
    raise "git #{args.join(' ')} failed: #{err}" unless status.success?
    out.strip
  end

  def run(command, env: {}, chdir: @root)
    out, err, status = Open3.capture3(env, *command, chdir: chdir)
    Run.new(out, err, status)
  end
end
