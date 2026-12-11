#!/opt/homebrew/opt/ruby/bin/ruby
require "fileutils"

USAGE = <<~TEXT
  link.rb - link the files of the dotfiles packages into $HOME
  usage: link.rb

  Links each file of the dotfiles packages into $HOME at the same relative path.
  A package is a top folder of the dotfiles, except docs, scripts, test and hidden folders.
    OK     the link points at the dotfiles file (a real file with the same content becomes a link)
    NG     a real file with different content is in the way; it is kept and the run exits 1
    PRUNE  a link the last run made whose dotfiles file is gone is removed, with its folder if empty
  __pycache__, .DS_Store and *.swp are not linked. The links made are kept in
  $XDG_STATE_HOME/dotfiles/links.txt. DOTFILES_DIR (default ~/.dotfiles) and HOME choose both sides.
TEXT

NOT_PACKAGES = %w[docs scripts test].freeze
NOT_LINKED = %w[__pycache__ .DS_Store].freeze

def main
  return puts(USAGE) if ARGV == ["-h"] || ARGV == ["--help"]
  abort "link.rb: usage: link.rb" unless ARGV.empty?

  dotfiles = ENV.fetch("DOTFILES_DIR", File.join(Dir.home, ".dotfiles"))
  manifest = File.join(ENV.fetch("XDG_STATE_HOME", File.join(Dir.home, ".local", "state")), "dotfiles", "links.txt")
  puts "linking dotfiles into #{shown(Dir.home)}..."
  pruned = links_left_by_last_run(manifest, dotfiles).each { |dest| prune(dest) }
  results = package_files(dotfiles).map { |source, dest| [dest, link(source, dest)] }
  made = results.select { |_, ok| ok }.map(&:first)
  FileUtils.mkdir_p(File.dirname(manifest))
  File.write(manifest, made.map { |dest| "#{dest}\n" }.join)
  report(made.size, results.size - made.size, pruned.size)
end

def links_left_by_last_run(manifest, dotfiles)
  return [] unless File.file?(manifest)

  File.readlines(manifest, chomp: true).select do |dest|
    File.symlink?(dest) && !File.exist?(dest) && File.readlink(dest).start_with?("#{dotfiles}/")
  end
end

def prune(dest)
  puts "  PRUNE: #{shown(dest)} -> #{File.readlink(dest)}"
  File.delete(dest)
  Dir.rmdir(File.dirname(dest)) if Dir.empty?(File.dirname(dest))
end

def package_files(dotfiles)
  return [] unless File.directory?(dotfiles)

  packages = Dir.children(dotfiles).sort.reject { |name| name.start_with?(".") || NOT_PACKAGES.include?(name) }
  packages.map { |name| File.join(dotfiles, name) }.select { |dir| File.directory?(dir) }.flat_map do |package|
    files_under(package).map { |source| [source, File.join(Dir.home, source.delete_prefix("#{package}/"))] }
  end
end

def files_under(dir)
  names = Dir.children(dir).sort.reject { |name| NOT_LINKED.include?(name) || name.end_with?(".swp") }
  names.flat_map do |name|
    path = File.join(dir, name)
    File.directory?(path) ? files_under(path) : [path]
  end
end

def link(source, dest)
  if File.file?(dest) && !File.symlink?(dest) && !FileUtils.identical?(source, dest)
    puts "  NG: #{shown(dest)} (a real file with different content; take it into the dotfiles first)"
    return false
  end
  FileUtils.mkdir_p(File.dirname(dest))
  FileUtils.ln_sf(source, dest)
  ok = File.symlink?(dest) && File.readlink(dest) == source
  puts ok ? "  OK: #{shown(dest)}" : "  NG: #{shown(dest)}"
  ok
end

def report(ok, ng, pruned)
  puts
  puts "total: OK=#{ok} NG=#{ng} PRUNED=#{pruned}"
  abort "link.rb: #{ng} files could not be linked (the NG lines above)" if ng > 0
end

def shown(path)
  path.sub(/\A#{Regexp.escape(Dir.home)}/, "~")
end

main
