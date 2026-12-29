require "yaml"

module Review
  class Criteria
    FILE = File.expand_path("../../acceptance-criteria.yml", __dir__)
    OVERRIDE = ".review-criteria.yml"
    ROLES = { first: "初見レビュー", adversarial: "敵対的レビュー" }

    def initialize(root: nil, file: FILE)
      @items = read(file)
      replace(File.join(root, OVERRIDE)) if root && File.exist?(File.join(root, OVERRIDE))
    end

    def of(role) = @items.select { it.fetch("role") == ROLES.fetch(role) }.map { it.fetch("text") }

    def all = @items.map { it.fetch("text") }

    private

    def read(file)
      data = YAML.safe_load_file(file)
      raise ArgumentError, "cannot read the criteria file: #{file}" unless valid?(data)
      data["criteria"].flat_map { it["items"] }
    end

    def replace(file)
      read_replacements(file).each do |from, to|
        index = @items.index { it["text"] == from }
        raise ArgumentError, "#{OVERRIDE}: no criteria text to replace: #{from}" unless index
        @items[index] = @items[index].merge("text" => to)
      end
    end

    def read_replacements(file)
      data = YAML.safe_load_file(file)
      raise ArgumentError, "#{OVERRIDE} must be replace: a list of from and to pairs" unless valid_replacements?(data)
      data["replace"].map { [it["from"], it["to"]] }
    rescue Psych::Exception => e
      raise ArgumentError, "#{OVERRIDE} is not valid YAML: #{e.message}"
    end

    def valid_replacements?(data)
      data.is_a?(Hash) && data.keys == ["replace"] && data["replace"].is_a?(Array) &&
        data["replace"].all? do |entry|
          entry.is_a?(Hash) && entry.keys.sort == %w[from to] && entry["from"].is_a?(String) && entry["to"].is_a?(String) &&
            !entry["from"].empty? && !entry["to"].empty?
        end
    end

    def valid?(data)
      data.is_a?(Hash) && data["criteria"].is_a?(Array) && data["criteria"].all? do |criterion|
        criterion.is_a?(Hash) && criterion["name"].is_a?(String) && criterion["items"].is_a?(Array) &&
          criterion["items"].all? { |item| item.is_a?(Hash) && item["role"].is_a?(String) && item["text"].is_a?(String) }
      end
    end
  end
end
