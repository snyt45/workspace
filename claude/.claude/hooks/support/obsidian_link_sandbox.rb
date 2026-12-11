require "fileutils"
require "tmpdir"
require_relative "hook_runner"

class ObsidianLinkSandbox
  HOOK = File.expand_path("../obsidian_link/obsidian_link.rb", __dir__)
  FAKE_OBS = <<~'RUBY'.freeze
    #!/usr/bin/ruby
    File.write(File.join(__dir__, "obs.calls"), ARGV.join(" ") + "\n", mode: "a")
  RUBY

  attr_reader :vault

  def initialize
    @home = File.realpath(Dir.mktmpdir("obsidian_link"))
    @vault = File.join(@home, "Library/Mobile Documents/iCloud~md~obsidian/Documents/my-vault")
    FileUtils.mkdir_p(File.join(@home, "bin"))
    File.write(obs, FAKE_OBS)
    File.chmod(0o755, obs)
  end

  def remove
    FileUtils.remove_entry(@home)
  end

  def write(file, write_type)
    input = { "tool_input" => { "file_path" => file }, "tool_response" => { "type" => write_type } }
    HookRunner.run(HOOK, input, env: { "HOME" => @home })
  end

  def opened_files
    calls = "#{obs}.calls"
    File.exist?(calls) ? File.readlines(calls, chomp: true) : []
  end

  private

  def obs
    File.join(@home, "bin", "obs")
  end
end
