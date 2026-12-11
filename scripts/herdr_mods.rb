#!/opt/homebrew/opt/ruby/bin/ruby
require "fileutils"
require "open3"

USAGE = <<~TEXT
  herdr_mods.rb - install the herdr-app parts listed in herdr-mods.txt
  usage: herdr_mods.rb

  Installs each herdr-app part in herdr-mods.txt (<name> <repository> <commit> <how to install>)
  at that commit, into $HERDR_APP_HOME (default ~/.config/herdr-app). A commit recorded in
  $HERDR_APP_HOME/.herdr-mods/<name> is not installed again.
  A part that needs Herdr running is skipped with a note when Herdr does not answer (run it
  again after opening Herdr). Any other failing install stops the run with exit 1.
  Installing into ~/.config/herdr-app runs link.rb at the end (herdr-nvim replaces the keys.json link).
  HERDR_MODS_LIST (the list) and HERDR_WAIT_SECONDS (default 60) are for tests.
TEXT

def main
  return puts(USAGE) if ARGV == ["-h"] || ARGV == ["--help"]
  abort "herdr_mods.rb: usage: herdr_mods.rb" unless ARGV.empty?

  default_app_home = File.join(Dir.home, ".config", "herdr-app")
  app_home = ENV.fetch("HERDR_APP_HOME", default_app_home)
  list = ENV.fetch("HERDR_MODS_LIST", File.expand_path("../herdr-mods.txt", __dir__))
  outcomes = mod_lines(list).map { |line| install(line, app_home) }
  relink_dotfiles if app_home == default_app_home
  return unless outcomes.include?(:skipped)

  puts "Herdr is not running, so some parts were skipped. Open Herdr, then run mise run herdr-mods again"
end

def mod_lines(list)
  File.readlines(list, chomp: true).reject { |line| line.start_with?("#") || line.strip.empty? }
end

def install(line, app_home)
  name, repo, commit, how = line.strip.split(/\s+/, 4)
  stamp = File.join(app_home, ".herdr-mods", name)
  if File.file?(stamp) && File.read(stamp).strip == commit
    puts "== #{name} already installed"
    return :already_installed
  end

  dir = checkout(name, repo, commit)
  start_herdr
  if system({ "HERDR_APP_HOME" => app_home }, "sh", "-c", how, chdir: dir)
    FileUtils.mkdir_p(File.dirname(stamp))
    File.write(stamp, "#{commit}\n")
    return :installed
  end
  abort "herdr_mods.rb: #{name}: install failed" if herdr_ready?

  puts "== #{name} skipped (it needs Herdr running)"
  :skipped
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

def start_herdr
  return if herdr_ready? || !system("command -v herdr-app > /dev/null")
  return unless system("open -g -a Herdr 2> /dev/null")

  Integer(ENV.fetch("HERDR_WAIT_SECONDS", "60")).times do
    return if herdr_ready?
    sleep 1
  end
end

def herdr_ready?
  system("herdr-app status > /dev/null 2>&1")
end

def relink_dotfiles
  system(File.join(__dir__, "link.rb"), out: File::NULL) || abort("herdr_mods.rb: link.rb failed. Run mise run link to see why")
end

def git(*args)
  system("git", *args) || abort("herdr_mods.rb: git #{args.join(' ')} failed")
end

main
