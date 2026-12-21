require "yaml"

module Criteria
  Invalid = Class.new(StandardError)
  AI_ROLES = %w[初見レビュー 敵対的レビュー]

  module_function

  # 例: [["価値がある", ["目的を満たしている"]], ["変更しやすい", ["責務が分かれている", "同じ知識が2か所に無い"]]]
  def items(text, roles: nil)
    criteria(text).filter_map do |criterion|
      names = criterion.fetch("items").select { roles.nil? || roles.include?(it.fetch("role")) }.map { it.fetch("text") }
      [criterion.fetch("name"), names] unless names.empty?
    end
  end

  # 例: ["計画の目的を満たしている", "計画の完了条件を満たしている"]
  def owned_by(text, role) = criteria(text).flat_map { |criterion| criterion.fetch("items").select { it.fetch("role") == role }.map { it.fetch("text") } }

  def criteria(text)
    YAML.safe_load(text).fetch("criteria").each { |criterion| criterion.fetch("name") && criterion.fetch("items").each { it.fetch("role") && it.fetch("text") } }
  rescue Psych::Exception, KeyError, NoMethodError => e
    raise Invalid, "cannot read the criteria file: #{e.message.lines.first.to_s.strip}"
  end
end
