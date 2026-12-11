#!/opt/homebrew/opt/ruby/bin/ruby
require "json"
require "open3"

USAGE = <<~TEXT.freeze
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
  terminals, status = Open3.capture2("hc", "ls", "--json", "--label", "name=#{name}")
  abort "pick_name: hc ls failed" unless status.success?
  !JSON.parse(terminals)["terminals"].empty?
end

characters = JSON.parse(File.read(CHARACTERS))["characters"].select { |character| character["role"] == ARGV.first }
free_name = characters.map { |character| character["name"] }.shuffle.find { |name| !used?(name) }
exit 1 unless free_name
puts free_name
