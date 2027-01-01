require_relative "repo"

module AgentLaunch
  DISCONNECT_FLAGS = %w[--strict-mcp-config --no-chrome].freeze

  def self.dotfiles?(folder)
    repo = Repo.at(folder)
    return false unless repo
    File.identical?(repo.common_dir, File.join(Dir.home, ".dotfiles/.git"))
  end

  def self.disconnect_flags(folder) = dotfiles?(folder) ? DISCONNECT_FLAGS : []
end
