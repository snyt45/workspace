#!/usr/bin/ruby
require "fileutils"

USAGE = <<~TEXT
  usage: install.rb

  Makes the portless proxy (HTTP) start at login, and starts it now.
    1. Copies sh.portless.proxy.plist next to this file into ~/Library/LaunchAgents
    2. If the agent is loaded already, unloads it and waits until it is gone
    3. Loads the copied plist with launchctl bootstrap
  Running it again restarts the proxy with the current plist.
TEXT

LABEL = "sh.portless.proxy".freeze

def main(args)
  return puts(USAGE) if args == ["-h"] || args == ["--help"]
  raise ToolError, "unknown argument: #{args.first}" unless args.empty?

  install
end

def install
  agent = LaunchAgent.new(LABEL, "gui/#{Process.uid}")
  installed_plist = File.join(Dir.home, "Library", "LaunchAgents", "#{LABEL}.plist")
  FileUtils.mkdir_p(File.dirname(installed_plist))
  FileUtils.cp(File.join(__dir__, "#{LABEL}.plist"), installed_plist)
  agent.unload if agent.loaded?
  agent.load(installed_plist)
end

class ToolError < StandardError; end

class LaunchAgent
  def initialize(label, domain)
    @label = label
    @domain = domain
  end

  def loaded?
    system("launchctl", "print", "#{@domain}/#{@label}", out: File::NULL, err: File::NULL) == true
  end

  def unload
    launchctl("bootout", "#{@domain}/#{@label}")
    sleep 1 while loaded?
  end

  def load(plist)
    launchctl("bootstrap", @domain, plist)
  end

  private

  def launchctl(*args)
    raise ToolError, "launchctl #{args.first} failed" unless system("launchctl", *args)
  end
end

begin
  main(ARGV)
rescue ToolError => e
  warn "install.rb: #{e.message}"
  exit 1
end
