require "yaml"

class YamlText
  attr_reader :data

  def initialize(text)
    @data = YAML.safe_load(text)
    @readable = true
  rescue Psych::Exception
    @data = nil
    @readable = false
  end

  def readable? = @readable
end
