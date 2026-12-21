require_relative "../lib/yaml_text"

class Criteria
  Invalid = Class.new(StandardError)
  ROLES = { first: "初見レビュー", adversarial: "敵対的レビュー" }

  def self.items(text, roles: nil) = new(text).items(roles:)

  def self.owned_by(text, role) = new(text).owned_by(role)

  def initialize(text)
    yaml = YamlText.new(text)
    raise Invalid, "cannot read the criteria file: not valid YAML" unless yaml.readable?
    wrong = wrong_place(yaml.data)
    raise Invalid, "cannot read the criteria file: wrong shape at #{wrong.empty? ? 'the top level' : wrong}" if wrong
    @criteria = yaml.data["criteria"]
  end

  def items(roles: nil)
    all = @criteria.map { |criterion| [criterion["name"], criterion["items"].select { roles.nil? || roles.include?(it["role"]) }.map { it["text"] }] }
    roles ? all.reject { |_, names| names.empty? } : all
  end

  def owned_by(role) = @criteria.flat_map { |criterion| criterion["items"].select { it["role"] == role }.map { it["text"] } }

  private

  def wrong_place(data)
    return "" unless data.is_a?(Hash)
    return "criteria" unless data["criteria"].is_a?(Array)
    data["criteria"].each_with_index do |criterion, i|
      here = "criteria[#{i}]"
      return here unless criterion.is_a?(Hash)
      return "#{here}.name" unless criterion["name"].is_a?(String)
      return "#{here}.items" unless criterion["items"].is_a?(Array)
      criterion["items"].each_with_index do |item, j|
        return "#{here}.items[#{j}]" unless item.is_a?(Hash)
        %w[role text].each { |key| return "#{here}.items[#{j}].#{key}" unless item[key].is_a?(String) }
      end
    end
    nil
  end
end
