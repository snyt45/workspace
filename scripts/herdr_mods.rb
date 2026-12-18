#!/opt/homebrew/opt/ruby/bin/ruby
require "fileutils"
require "open3"

USAGE = <<~TEXT
  herdr_mods.rb - install the herdr-app parts listed in herdr-mods.txt
  usage: herdr_mods.rb

  Installs each herdr-app part in herdr-mods.txt (<name> <repository> <commit> <how to install>)
  at that commit, into $HERDR_APP_HOME (default ~/.config/herdr-app). A commit recorded in
  $HERDR_APP_HOME/.herdr-mods/<name> is not installed again. A failing install stops the run
  with exit 1. HERDR_MODS_LIST (the list) is for tests.
TEXT

def main
  return puts(USAGE) if ARGV == ["-h"] || ARGV == ["--help"]
  abort "herdr_mods.rb: usage: herdr_mods.rb" unless ARGV.empty?

  app_home = ENV.fetch("HERDR_APP_HOME", File.join(Dir.home, ".config", "herdr-app"))
  list = ENV.fetch("HERDR_MODS_LIST", File.expand_path("../herdr-mods.txt", __dir__))
  mod_lines(list).each { install(it, app_home) }
end

def mod_lines(list)
  File.readlines(list, chomp: true).reject { it.start_with?("#") || it.strip.empty? }
end

def install(line, app_home)
  name, repo, commit, how = line.strip.split(/\s+/, 4)
  stamp = File.join(app_home, ".herdr-mods", name)
  if File.file?(stamp) && File.read(stamp).strip == commit
    puts "== #{name} already installed"
    return
  end

  dir = checkout(name, repo, commit)
  system({ "HERDR_APP_HOME" => app_home }, "sh", "-c", how, chdir: dir) || abort("herdr_mods.rb: #{name}: install failed")
  FileUtils.mkdir_p(File.dirname(stamp))
  File.write(stamp, "#{commit}\n")
end

def checkout(name, repo, commit)
  dir = File.join(ENV.fetch("XDG_CACHE_HOME", File.join(Dir.home, ".cache")), "herdr-mods", name)
  git("clone", "-q", repo, dir) unless File.directory?(File.join(dir, ".git"))
  git("-C", dir, "fetch", "-q", "origin") unless system("git", "-C", dir, "cat-file", "-e", "#{commit}^{commit}", err: File::NULL)
  git("-C", dir, "checkout", "-q", "--detach", commit)
  summary, = Open3.capture2("git", "-C", dir, "log", "-1", "--format=%h %cs")
  puts "== #{name} #{summary.strip}"
  dir
end

def git(*args)
  system("git", *args) || abort("herdr_mods.rb: git #{args.join(' ')} failed")
end

main
