require_relative "../../../../scripts/test/support/sandbox"

class ObsidianLinkSandbox < Sandbox
  HOOK = File.expand_path("../obsidian_link/obsidian_link.rb", __dir__)

  def initialize
    super
    fake_command("obs")
  end

  def vault
    path("Library/Mobile Documents/iCloud~md~obsidian/Documents/my-vault")
  end

  def claude_wrote(file, write_type)
    input = { "tool_input" => { "file_path" => file }, "tool_response" => { "type" => write_type } }
    run_ruby(HOOK, input: input.to_json, env: { "HOME" => root })
  end

  def opened_files
    calls("obs").map { |argv| argv.join(" ") }
  end
end
