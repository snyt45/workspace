require_relative "../lib/yaml_file"

module Criteria
  Invalid = Class.new(StandardError)
  ROLES = { first: "初見レビュー", adversarial: "敵対的レビュー" }
  SHAPE = Shape.record(criteria: { type: "array", items: Shape.record(name: Shape::TEXT, items: { type: "array", items: Shape.record(role: Shape::TEXT, text: Shape::TEXT) }) })

  module_function

  def items(text, roles: nil)
    all = criteria(text).map { |criterion| [criterion["name"], criterion["items"].select { roles.nil? || roles.include?(it["role"]) }.map { it["text"] }] }
    roles ? all.reject { |_, names| names.empty? } : all
  end

  def owned_by(text, role) = criteria(text).flat_map { |criterion| criterion["items"].select { it["role"] == role }.map { it["text"] } }

  def criteria(text)
    file = YamlFile.read(text, SHAPE)
    raise Invalid, "cannot read the criteria file: #{reason(file.problems)}" unless file.valid?
    file.data["criteria"]
  end

  def reason(problems)
    return "not valid YAML" if problems == YamlFile::YAML_UNREADABLE
    "wrong shape at #{YamlFile.describe(problems.first).then { it.empty? ? "the top level" : it }}"
  end
end
