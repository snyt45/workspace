#!/usr/bin/ruby
require "fileutils"

USAGE = <<~TEXT
  usage: link.rb

  Links every file of the dotfiles packages into $HOME, at the same relative path.
  A package is a top folder of the dotfiles, except docs, scripts and hidden folders.

    OK     the link points at the dotfiles file
    NG     a real file with different content is in the way. It is kept, and the run exits 1
           (take it into the dotfiles first). A real file with the same content becomes a link
    PRUNE  a link made by the last run whose dotfiles file is gone is removed

  __pycache__, .DS_Store and *.swp are not linked.
  The links made are kept in $XDG_STATE_HOME/dotfiles/links.txt for the next PRUNE.
  DOTFILES_DIR (default ~/.dotfiles) and HOME choose both sides.
TEXT

def main(args)
  return puts(USAGE) if args == ["-h"] || args == ["--help"]
  raise ToolError, "unknown argument: #{args.first}" unless args.empty?

  exit(link_all ? 0 : 1)
end

def link_all
  dotfiles = Dotfiles.new(ENV.fetch("DOTFILES_DIR", File.join(Dir.home, ".dotfiles")))
  manifest = Manifest.new(state_home)
  tally = Tally.new
  puts "dotfilesのシンボリックリンクを作成中..."
  manifest.links_into(dotfiles.root).select(&:broken?).each { |link| prune(link, tally) }
  manifest.save(dotfiles.links.select { |link| place(link, tally) })
  report(tally)
end

def prune(link, tally)
  puts "  PRUNE: #{shown(link.dest)} -> #{link.target}"
  link.remove
  tally.pruned += 1
end

def place(link, tally)
  if link.blocked_by_real_file?
    puts "  NG(実ファイルの中身が違う。先に dotfiles へ取り込む): #{shown(link.dest)}"
  elsif link.make
    puts "  OK: #{shown(link.dest)}"
    tally.ok += 1
    return true
  else
    puts "  NG: #{shown(link.dest)}"
  end
  tally.ng += 1
  false
end

def report(tally)
  puts
  puts "合計: OK=#{tally.ok} NG=#{tally.ng} PRUNED=#{tally.pruned}"
  if tally.ng > 0
    puts "一部リンクに失敗しています。確認してください。"
    return false
  end
  puts "すべてのリンクが正常に作成されました。"
  true
end

class ToolError < StandardError; end

Tally = Struct.new(:ok, :ng, :pruned) do
  def initialize
    super(0, 0, 0)
  end
end

class Link
  attr_reader :source, :dest

  def initialize(source, dest)
    @source = source
    @dest = dest
  end

  def blocked_by_real_file?
    File.file?(dest) && !File.symlink?(dest) && !FileUtils.identical?(source, dest)
  end

  def make
    FileUtils.mkdir_p(File.dirname(dest))
    FileUtils.ln_sf(source, dest)
    File.symlink?(dest) && File.readlink(dest) == source
  rescue SystemCallError
    false
  end

  def target
    File.readlink(dest)
  end

  def broken?
    File.symlink?(dest) && !File.exist?(dest)
  end

  def remove
    File.delete(dest)
    Dir.rmdir(File.dirname(dest))
  rescue SystemCallError
    nil
  end
end

class Dotfiles
  NOT_PACKAGES = %w[docs scripts].freeze
  NOT_LINKED = %w[__pycache__ .DS_Store].freeze

  attr_reader :root

  def initialize(root)
    @root = root
  end

  def links
    packages.flat_map do |package|
      files_under(package).map { |file| Link.new(file, File.join(Dir.home, file.delete_prefix("#{package}/"))) }
    end
  end

  private

  def packages
    return [] unless File.directory?(root)

    Dir.children(root).sort
       .reject { |name| name.start_with?(".") || NOT_PACKAGES.include?(name) }
       .map { |name| File.join(root, name) }
       .select { |path| File.directory?(path) }
  end

  def files_under(dir)
    Dir.children(dir).sort.flat_map do |name|
      path = File.join(dir, name)
      next [] if NOT_LINKED.include?(name) || name.end_with?(".swp")
      File.directory?(path) ? files_under(path) : [path]
    end
  end
end

class Manifest
  def initialize(state_home)
    @path = File.join(state_home, "dotfiles", "links.txt")
  end

  def links_into(dotfiles_root)
    return [] unless File.file?(@path)
    File.readlines(@path, chomp: true)
        .map { |dest| Link.new(nil, dest) }
        .select { |link| File.symlink?(link.dest) && link.target.start_with?("#{dotfiles_root}/") }
  end

  def save(links)
    FileUtils.mkdir_p(File.dirname(@path))
    File.write(@path, links.map { |link| "#{link.dest}\n" }.join)
  end
end

def state_home
  ENV.fetch("XDG_STATE_HOME", File.join(Dir.home, ".local", "state"))
end

def shown(path)
  path.sub(/\A#{Regexp.escape(Dir.home)}/, "~")
end

begin
  main(ARGV)
rescue ToolError => e
  warn "link.rb: #{e.message}"
  exit 2
end
