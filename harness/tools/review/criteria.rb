require "yaml"

module Criteria
  Invalid = Class.new(StandardError)

  module_function

  # 例: [["価値がある", ["目的を満たしている"]], ["変更しやすい", ["責務が分かれている", "同じ知識が2か所に無い"]]]
  def items(text)
    YAML.safe_load(text).fetch("criteria").map { |criterion| [criterion.fetch("name"), criterion.fetch("items").map { it.fetch("text") }] }
  rescue Psych::Exception, KeyError, NoMethodError => e
    raise Invalid, "cannot read the criteria file: #{e.message.lines.first.to_s.strip}"
  end
end
