#!/usr/bin/ruby
require "fileutils"

USAGE = <<~TEXT
  usage: install.rb

  Makes the portless proxy (HTTP) start at login, and starts it now.
    1. Copies sh.portless.proxy.plist next to this file into ~/Library/LaunchAgents
    2. If the agent is registered already, unregisters it (launchctl bootout) and waits until it is gone
    3. Registers the copied plist (launchctl bootstrap), which starts the proxy
  Running it again restarts the proxy with the current plist.
  Exits 1 when launchctl fails or on a wrong argument.
TEXT

LABEL = "sh.portless.proxy".freeze

def main(args)
  case args
  when ["-h"], ["--help"] then puts USAGE
  when [] then cmd_install
  else raise Failure, "unknown argument: #{args.first}"
  end
end

def cmd_install
  agent = LaunchAgent.new(LABEL)
  installed_plist = File.join(Dir.home, "Library", "LaunchAgents", "#{LABEL}.plist")
  FileUtils.mkdir_p(File.dirname(installed_plist))
  FileUtils.cp(File.join(__dir__, "#{LABEL}.plist"), installed_plist)
  agent.unregister if agent.registered?
  agent.register(installed_plist)
end

class Failure < StandardError; end

class LaunchAgent
  def initialize(label)
    @label = label
    @domain = "gui/#{Process.uid}"
  end

  def registered?
    system("launchctl", "print", "#{@domain}/#{@label}", out: File::NULL, err: File::NULL) == true
  end

  def unregister
    launchctl("bootout", "#{@domain}/#{@label}")
    sleep 1 while registered?
  end

  def register(plist)
    launchctl("bootstrap", @domain, plist)
  end

  private

  def launchctl(*args)
    raise Failure, "launchctl #{args.first} failed" unless system("launchctl", *args)
  end
end

begin
  main(ARGV)
rescue Failure => e
  warn "install.rb: #{e.message}"
  exit 1
end
