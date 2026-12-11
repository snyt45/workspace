#!/usr/bin/ruby
require "fileutils"
require "open3"

USAGE = <<~TEXT
  usage: herdr_mods.rb

  Installs the herdr-app parts listed in herdr-mods.txt, at the commit written there.
  Running it again changes nothing.

  Each line of the list is: <name> <repository> <commit> <how to install>
    1. The repository is cloned to ~/.cache/herdr-mods/<name> and checked out at the commit
    2. <how to install> runs with sh -c inside it. The install goes to $HERDR_APP_HOME
       (default ~/.config/herdr-app)
    3. The commit is recorded in $HERDR_APP_HOME/.herdr-mods/<name>. A recorded commit is skipped

  Some parts (herdr-nvim) install only while Herdr is running. Herdr is opened in the
  background and waited for. If it still does not answer, a failing install is skipped
  with a note (not recorded, so the next run installs it). A failing install while
  Herdr answers stops the run with exit 1.

  When installing into ~/.config/herdr-app, link.rb runs at the end, because the
  herdr-nvim installer replaces the keys.json link with a real file.

  HERDR_MODS_LIST (the list) and HERDR_WAIT_SECONDS (default 60) are for tests.
TEXT

def main(args)
  return puts(USAGE) if args == ["-h"] || args == ["--help"]
  raise ToolError, "unknown argument: #{args.first}" unless args.empty?

  install_all
end

def install_all
  ENV["HERDR_APP_HOME"] = app_home
  herdr = Herdr.new(Integer(ENV.fetch("HERDR_WAIT_SECONDS", "60")))
  records = InstallRecords.new(app_home)
  checkouts = Checkouts.new(File.join(cache_home, "herdr-mods"))
  skipped = ModList.read(list_path).reject { |mod| install(mod, herdr, records, checkouts) }
  relink_keys if app_home == default_app_home
  return if skipped.empty?
  puts "Herdr が動いていないため、入っていない物があります。Herdr を開いてから mise run herdr-mods を打ってください"
end

def install(mod, herdr, records, checkouts)
  if records.installed?(mod)
    puts "== #{mod.name} 入れ済み"
    return true
  end
  dir = checkouts.at_commit(mod)
  puts "== #{mod.name} #{git_summary(dir)}"
  herdr.start
  return records.record(mod) if run_install(mod.how, dir)
  raise ToolError, "#{mod.name}: 入れ方が失敗しました" if herdr.ready?

  warn "== #{mod.name}: Herdr が動いていないので、一部は入っていません。Herdr を開いてから mise run herdr-mods"
  false
end

def relink_keys
  return if system(File.join(__dir__, "link.rb"), out: File::NULL)
  raise ToolError, "link.rb failed"
end

class ToolError < StandardError; end

Mod = Struct.new(:name, :repo, :commit, :how)

class ModList
  def self.read(path)
    File.readlines(path, chomp: true)
        .reject { |line| line.start_with?("#") || line.strip.empty? }
        .map { |line| Mod.new(*line.strip.split(/\s+/, 4)) }
  end
end

class InstallRecords
  def initialize(app_home)
    @dir = File.join(app_home, ".herdr-mods")
  end

  def installed?(mod)
    File.file?(stamp(mod)) && File.read(stamp(mod)).strip == mod.commit
  end

  def record(mod)
    FileUtils.mkdir_p(@dir)
    File.write(stamp(mod), "#{mod.commit}\n")
    true
  end

  private

  def stamp(mod)
    File.join(@dir, mod.name)
  end
end

class Checkouts
  def initialize(cache_dir)
    @cache_dir = cache_dir
  end

  def at_commit(mod)
    dir = File.join(@cache_dir, mod.name)
    git("clone", "-q", mod.repo, dir) unless File.directory?(File.join(dir, ".git"))
    git("-C", dir, "fetch", "-q", "origin") unless git_ok?("-C", dir, "cat-file", "-e", "#{mod.commit}^{commit}")
    git("-C", dir, "checkout", "-q", "--detach", mod.commit)
    dir
  end
end

class Herdr
  def initialize(wait_seconds)
    @wait_seconds = wait_seconds
  end

  def ready?
    quiet_success?("herdr-app", "status")
  end

  def start
    return if ready?
    return unless quiet_success?("open", "-g", "-a", "Herdr")
    @wait_seconds.times do
      return if ready?
      sleep 1
    end
  end
end

def app_home
  ENV.fetch("HERDR_APP_HOME", default_app_home)
end

def default_app_home
  File.join(Dir.home, ".config", "herdr-app")
end

def cache_home
  ENV.fetch("XDG_CACHE_HOME", File.join(Dir.home, ".cache"))
end

def list_path
  ENV.fetch("HERDR_MODS_LIST", File.expand_path("../herdr-mods.txt", __dir__))
end

def run_install(how, dir)
  system("sh", "-c", how, chdir: dir)
end

def git(*args)
  raise ToolError, "git #{args.join(' ')} failed" unless system("git", *args)
end

def git_ok?(*args)
  quiet_success?("git", *args)
end

def git_summary(dir)
  Open3.capture2("git", "-C", dir, "log", "-1", "--format=%h %cs").first.strip
end

def quiet_success?(*command)
  system(*command, out: File::NULL, err: File::NULL) == true
end

begin
  main(ARGV)
rescue ToolError => e
  warn "herdr_mods.rb: #{e.message}"
  exit 1
end
