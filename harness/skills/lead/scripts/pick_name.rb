#!/opt/homebrew/opt/ruby/bin/ruby
require "json"
require_relative "../../../tools/lib/hc"

USAGE = <<~TEXT
  pick_name - print a random character name of the role that no live hc terminal has as its name label
  usage: pick_name.rb lead|worker   (names: ~/.config/herdr-app/mods/agent-cards/characters.json; none free: exit 1)
TEXT
CHARACTERS = File.expand_path("~/.config/herdr-app/mods/agent-cards/characters.json")

if ARGV == ["-h"] || ARGV == ["--help"]
  puts USAGE
  exit
end
abort "pick_name: usage: pick_name.rb lead|worker" unless ARGV == ["lead"] || ARGV == ["worker"]

def used?(name)
  !Hc.json("ls", "--json", "--label", "name=#{name}")["terminals"].empty?
rescue Hc::Failed => e
  abort "pick_name: #{e.message}"
end

characters = JSON.parse(File.read(CHARACTERS))["characters"].select { it["role"] == ARGV.first }
free_name = characters.map { it["name"] }.shuffle.find { !used?(it) }
exit 1 unless free_name
puts free_name
