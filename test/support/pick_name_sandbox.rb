require "json"
require_relative "sandbox"

class PickNameSandbox < Sandbox
  PICK_NAME = File.join(DOTFILES, "claude/.claude/skills/lead/scripts/pick_name.rb")
  CHARACTERS = [
    { "name" => "ace", "role" => "lead" },
    { "name" => "moss", "role" => "worker" },
    { "name" => "fern", "role" => "worker" },
  ].freeze

  def initialize
    super
    write(".config/herdr-app/mods/agent-cards/characters.json", { "characters" => CHARACTERS }.to_json)
  end

  def pick(role, used: [])
    replies = { "ls" => terminals([]) }
    used.each { |name| replies["ls --json --label name=#{name}"] = terminals([name]) }
    fake_command("hc", replies: replies)
    run_ruby(PICK_NAME, role, env: { "HOME" => root })
  end

  private

  def terminals(names)
    { "terminals" => names.map { |name| { "labels" => { "name" => name } } } }.to_json
  end
end
