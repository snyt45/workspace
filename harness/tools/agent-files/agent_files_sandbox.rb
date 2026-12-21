require_relative "../../../test/support/bin_tool_sandbox"

class AgentFilesSandbox < BinToolSandbox
  FOLDER = File.join(DOTFILES, "harness/tools/agent-files")
  AGENT_FILES = File.join(FOLDER, "agent-files")
  CSS = File.join(FOLDER, "agent-files.css")
end
