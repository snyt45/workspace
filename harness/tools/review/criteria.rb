require "yaml"

module Review
  class Criteria
    FILE = File.expand_path("../../acceptance-criteria.yml", __dir__)
    ROLES = { first: "初見レビュー", adversarial: "敵対的レビュー" }

    def initialize(file = FILE)
      data = YAML.safe_load_file(file)
      raise ArgumentError, "cannot read the criteria file" unless valid?(data)
      @items = data["criteria"].flat_map { it["items"] }
    end

    def of(role) = @items.select { it.fetch("role") == ROLES.fetch(role) }.map { it.fetch("text") }

    def all = @items.select { ROLES.value?(it.fetch("role")) }.map { it.fetch("text") }

    private

    def valid?(data)
      data.is_a?(Hash) && data["criteria"].is_a?(Array) && data["criteria"].all? do |criterion|
        criterion.is_a?(Hash) && criterion["name"].is_a?(String) && criterion["items"].is_a?(Array) &&
          criterion["items"].all? { |item| item.is_a?(Hash) && item["role"].is_a?(String) && item["text"].is_a?(String) }
      end
    end
  end
end
