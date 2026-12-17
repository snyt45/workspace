#!/opt/homebrew/opt/ruby/bin/ruby
require "open3"

USAGE = <<~TEXT
  gh_extensions.rb - install the gh extensions listed in gh-extensions.txt
  usage: gh_extensions.rb

  Installs each extension in gh-extensions.txt (<repository> <tag>) pinned to that tag.
  An extension already at the tag is left alone; one at another version is removed and
  installed again at the tag. Needs gh signed in (mise run system does it).
  GH_EXTENSIONS_LIST (the list) is for tests.
TEXT

def main
  return puts(USAGE) if ARGV == ["-h"] || ARGV == ["--help"]
  abort "gh_extensions.rb: usage: gh_extensions.rb" unless ARGV.empty?

  list = ENV.fetch("GH_EXTENSIONS_LIST", File.expand_path("../gh-extensions.txt", __dir__))
  wanted = File.readlines(list, chomp: true).reject { it.start_with?("#") || it.strip.empty? }.map { it.split }
  installed = installed_extensions
  wanted.each { |repo, tag| install(repo, tag, installed[repo]) }
end

# { "github/gh-pr-artifact" => "v0.3.0" }（gh extension list は タブ区切りで 名前・リポジトリ・版）
def installed_extensions
  out, err, status = Open3.capture3("gh", "extension", "list")
  abort "gh_extensions.rb: gh extension list failed: #{err.strip}" unless status.success?
  out.lines(chomp: true).to_h { it.split("\t").values_at(1, 2) }
end

def install(repo, tag, current)
  if current == tag
    puts "== #{repo} #{tag} already installed"
    return
  end
  puts "== #{repo} #{tag}"
  name = repo.split("/").last.delete_prefix("gh-")
  run("gh", "extension", "remove", name) if current
  run("gh", "extension", "install", repo, "--pin", tag)
end

def run(*command)
  system(*command) || abort("gh_extensions.rb: #{command.join(' ')} failed")
end

main
