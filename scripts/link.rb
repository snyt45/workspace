#!/usr/bin/ruby
require "fileutils"

USAGE = <<~TEXT
  usage: link.rb

  Links every file of the dotfiles packages into $HOME, at the same relative path.
  A package is a top folder of the dotfiles, except docs, scripts and hidden folders.

    OK     the link points at the dotfiles file
    NG     a real file with different content is in the way. It is kept (take it into
           the dotfiles first). A real file with the same content becomes a link
    PRUNE  a link made by the last run whose dotfiles file is gone is removed,
           and its folder too when it is left empty

  __pycache__, .DS_Store and *.swp are not linked.
  The links made are kept in $XDG_STATE_HOME/dotfiles/links.txt for the next PRUNE.
  DOTFILES_DIR (default ~/.dotfiles) and HOME choose both sides.
  Exits 0 when all is OK, 1 on NG, a failure or a wrong argument.
TEXT

def main(args)
  case args
  when ["-h"], ["--help"] then puts USAGE
  when [] then cmd_link
  else raise Failure, "unknown argument: #{args.first}"
  end
end

def cmd_link
  dotfiles = Dotfiles.new(ENV.fetch("DOTFILES_DIR", File.join(Dir.home, ".dotfiles")))
  manifest = Manifest.new(state_home)
  puts "dotfilesのシンボリックリンクを作成中..."
  pruned = manifest.links_into(dotfiles.root).select(&:broken?).each { |link| prune(link) }
  by_outcome = dotfiles.links.group_by { |link| place(link) }
  made = by_outcome.fetch(:ok, [])
  manifest.save(made)
  all_ok = report(ok: made.size, ng: by_outcome.fetch(:ng, []).size, pruned: pruned.size)
  exit 1 unless all_ok
end

def prune(link)
  puts "  PRUNE: #{shown(link.dest)} -> #{link.source}"
  link.remove
end

def place(link)
  if link.blocked_by_real_file?
    puts "  NG(実ファイルの中身が違う。先に dotfiles へ取り込む): #{shown(link.dest)}"
    :ng
  elsif link.make
    puts "  OK: #{shown(link.dest)}"
    :ok
  else
    puts "  NG: #{shown(link.dest)}"
    :ng
  end
end

def report(ok:, ng:, pruned:)
  puts
  puts "合計: OK=#{ok} NG=#{ng} PRUNED=#{pruned}"
  if ng > 0
    puts "一部リンクに失敗しています。確認してください。"
    return false
  end
  puts "すべてのリンクが正常に作成されました。"
  true
end

class Failure < StandardError; end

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

  def broken?
    File.symlink?(dest) && !File.exist?(dest)
  end

  def remove
    File.delete(dest)
    remove_folder_if_empty
  rescue SystemCallError => e
    raise Failure, e.message
  end

  private

  def remove_folder_if_empty
    Dir.rmdir(File.dirname(dest))
  rescue Errno::ENOTEMPTY, Errno::ENOENT
    nil
  end
end

class Dotfiles
  NOT_PACKAGES = %w[docs scripts].freeze
  NOT_LINKED_NAMES = %w[__pycache__ .DS_Store].freeze
  NOT_LINKED_EXTENSIONS = %w[.swp].freeze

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
    Dir.children(dir).sort.select { |name| linked?(name) }.flat_map do |name|
      path = File.join(dir, name)
      File.directory?(path) ? files_under(path) : [path]
    end
  end

  def linked?(name)
    !NOT_LINKED_NAMES.include?(name) && !NOT_LINKED_EXTENSIONS.include?(File.extname(name))
  end
end

class Manifest
  def initialize(state_home)
    @path = File.join(state_home, "dotfiles", "links.txt")
  end

  def links_into(dotfiles_root)
    return [] unless File.file?(@path)

    File.readlines(@path, chomp: true)
        .select { |dest| File.symlink?(dest) }
        .map { |dest| Link.new(File.readlink(dest), dest) }
        .select { |link| link.source.start_with?("#{dotfiles_root}/") }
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
rescue Failure => e
  warn "link.rb: #{e.message}"
  exit 1
end
