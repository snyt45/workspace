#!/opt/homebrew/opt/ruby/bin/ruby
require "json"

class ClaudePlugins
  SETTINGS_FILE = File.expand_path("../claude/.claude/settings.json", __dir__)

  def initialize(settings)
    @marketplaces = settings.fetch("extraKnownMarketplaces").values.map { it.fetch("source").fetch("repo") }
    @enabled_plugins = settings.fetch("enabledPlugins").select { |_plugin, enabled| enabled }.keys
  end

  def call
    @marketplaces.each { claude("plugin", "marketplace", "add", it) }
    @enabled_plugins.each { claude("plugin", "install", it) }
  end

  private

  def claude(*arguments) = system("claude", *arguments, exception: true)
end

ClaudePlugins.new(JSON.parse(File.read(ClaudePlugins::SETTINGS_FILE))).call
