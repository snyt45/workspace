#!/opt/homebrew/opt/ruby/bin/ruby
require "digest"
require "fileutils"
require "tmpdir"

class TerminalBrowserInstall
  VERSION = "0.19.0"
  URL = "https://github.com/zenbu-labs/terminal-browser/releases/download/v#{VERSION}/terminal-browser-darwin-arm64.tar.gz"
  SHA256 = "ea489bb64aa1b90edbe32b263e8f7ecc9da0e0fda38e200aa7efdb3c436b6e34"

  USAGE = <<~TEXT
    terminal_browser.rb - install terminal-browser #{VERSION}
    usage: terminal_browser.rb

    Downloads the release archive, checks its SHA-256 and unpacks it into
    ~/.local/share/terminal-browser-dist/#{VERSION}. Does nothing if that folder exists.
    Never runs terminal-browser (its first run links into the skills folders, e.g. ~/.claude).
    TERMINAL_BROWSER_DIR (the folder holding the versions), TERMINAL_BROWSER_URL and
    TERMINAL_BROWSER_SHA256 are for tests.
  TEXT

  def initialize(env)
    versions = env.fetch("TERMINAL_BROWSER_DIR") { File.join(Dir.home, ".local/share/terminal-browser-dist") }
    @destination = File.join(versions, VERSION)
    @url = env.fetch("TERMINAL_BROWSER_URL", URL)
    @sha256 = env.fetch("TERMINAL_BROWSER_SHA256", SHA256)
  end

  def call
    return puts("== terminal-browser #{VERSION} already installed") if File.directory?(@destination)

    puts "== terminal-browser #{VERSION}"
    Dir.mktmpdir("terminal-browser-") do |work|
      archive = download(work)
      verify(archive)
      move_into_place(unpack(archive, work))
    end
  end

  private

  def download(work)
    archive = File.join(work, "archive.tar.gz")
    run("curl", "-fsSL", "-o", archive, @url)
    archive
  end

  def verify(archive)
    actual = Digest::SHA256.file(archive).hexdigest
    abort "terminal_browser.rb: SHA-256 mismatch, nothing installed\n  expected #{@sha256}\n  actual   #{actual}" unless actual == @sha256
  end

  def unpack(archive, work)
    run("tar", "-xzf", archive, "-C", work)
    File.join(work, "terminal-browser")
  end

  def move_into_place(unpacked)
    FileUtils.mkdir_p(File.dirname(@destination))
    File.rename(unpacked, @destination)
  end

  def run(*command)
    system(*command) || abort("terminal_browser.rb: #{command.join(' ')} failed")
  end
end

if ARGV == ["-h"] || ARGV == ["--help"]
  puts TerminalBrowserInstall::USAGE
elsif ARGV.empty?
  TerminalBrowserInstall.new(ENV).call
else
  abort "terminal_browser.rb: usage: terminal_browser.rb"
end
