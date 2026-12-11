require "json"
require_relative "sandbox"

class PickNameSandbox < Sandbox
  PICK_NAME = File.join(DOTFILES, "claude/.claude/skills/lead/scripts/pick_name.rb")
  CHARACTERS = [
    { "name" => "ace", "role" => "lead" },
    { "name" => "moss", "role" => "worker" },
    { "name" => "fern", "role" => "worker" },
  ]

  def initialize
    super
    write(".config/herdr-app/mods/agent-cards/characters.json", { "characters" => CHARACTERS }.to_json)
  end

  def pick(role, used: [])
    replies = { "ls" => terminals([]) }
    used.each { replies["ls --json --label name=#{it}"] = terminals([it]) }
    fake_command("hc", replies:)
    run_ruby(PICK_NAME, role, env: { "HOME" => root })
  end

  private

  def terminals(names) = { "terminals" => names.map { { "labels" => { "name" => it } } } }.to_json
end
