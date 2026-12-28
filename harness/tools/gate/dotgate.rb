require "open3"
require "yaml"
require_relative "../lib/plan"
require_relative "failed"

class Gate::Dotgate
  NAME = ".gate"
  NO_BEFORE_PUSH = "no push.before command in #{NAME}, nothing to run"
  TOP_KEYS = %w[check merge push].freeze
  CHECK_KEYS = %w[run when].freeze
  MERGE_KEYS = %w[after].freeze
  PUSH_KEYS = %w[before].freeze

  attr_reader :text

  def self.in?(dir) = File.exist?(File.join(dir, NAME))

  def initialize(dir)
    @dir = dir
    file = File.join(dir, NAME)
    @text = File.file?(file) ? File.read(file, encoding: "UTF-8") : ""
    @data = load(@text)
  end

  def rules = @data.fetch("check").flat_map { |item| item["when"].map { |glob| [glob, item["run"]] } }

  def checks(paths)
    hits = rules.flat_map { |glob, command| paths.select { Plan.matches?(glob, it) }.map { [command, it] } }
    hits.group_by(&:first).transform_values { |pairs| paths & pairs.map(&:last) }
  end

  def run(command, paths, at: @dir) = Open3.capture2e({ "GATE_FILES" => paths.join("\n") }, command, chdir: at)

  def uncovered(paths) = paths - checks(paths).values.flatten

  def before_push_steps = @data.dig("push", "before") || []
  def cleanup_steps = @data.dig("merge", "after") || []

  private

  def load(text)
    parsed = parse_yaml(text)
    fail_at("expected a mapping with #{TOP_KEYS.join(', ')}") unless parsed.is_a?(Hash)
    reject_unknown(parsed, TOP_KEYS, "the top level")
    {
      "check" => parse_checks(parsed["check"]),
      "merge" => parse_section(parsed["merge"], "merge", MERGE_KEYS),
      "push" => parse_section(parsed["push"], "push", PUSH_KEYS),
    }
  end

  def parse_yaml(text)
    documents = Psych.parse_stream(text).children
    return {} if documents.empty?
    fail_at("invalid YAML: multiple documents, the second starts at line #{documents[1].start_line + 1}") if documents.size > 1
    reject_duplicate_keys(documents.first.root)
    loaded = YAML.safe_load(text)
    loaded.nil? ? {} : loaded
  rescue Psych::Exception => e
    fail_at(invalid_yaml_message(e))
  end

  def invalid_yaml_message(error)
    return "invalid YAML at line #{error.line}, column #{error.column}: #{error.problem}" if error.is_a?(Psych::SyntaxError)
    "invalid YAML: #{error.message.lines.first.to_s.strip}"
  end

  def reject_duplicate_keys(node)
    return unless node
    if node.is_a?(Psych::Nodes::Mapping)
      seen = {}
      node.children.each_slice(2) do |key, value|
        if key.is_a?(Psych::Nodes::Scalar)
          fail_at("merge key \"<<\" is not allowed at line #{key.start_line + 1}") if key.value == "<<"
          fail_at("duplicate key #{key.value.inspect} at line #{key.start_line + 1}") if seen.key?(key.value)
          seen[key.value] = true
        end
        reject_duplicate_keys(value)
      end
    elsif node.respond_to?(:children) && node.children
      node.children.each { reject_duplicate_keys(it) }
    end
  end

  def parse_checks(value)
    return [] if value.nil?
    fail_at("check must be a list") unless value.is_a?(Array)
    value.each_with_index.map do |item, index|
      where = "check item #{index + 1}"
      fail_at("#{where} must be a mapping with run and when") unless item.is_a?(Hash)
      reject_unknown(item, CHECK_KEYS, where)
      missing = CHECK_KEYS - item.keys
      fail_at("#{where} is missing #{missing.first}") unless missing.empty?
      fail_at("#{where}: run must be a command string") unless item["run"].is_a?(String) && !item["run"].strip.empty?
      { "run" => item["run"], "when" => strings(item["when"], "#{where}: when") }
    end
  end

  def parse_section(value, name, keys)
    return {} if value.nil?
    fail_at("#{name} must be a mapping with #{keys.join(', ')}") unless value.is_a?(Hash)
    reject_unknown(value, keys, name)
    key = keys.first
    value[key].nil? ? {} : { key => strings(value[key], "#{name}: #{key}") }
  end

  def reject_unknown(hash, allowed, where)
    unknown = hash.keys - allowed
    fail_at("unknown key #{unknown.first.inspect} at #{where} (allowed: #{allowed.join(', ')})") unless unknown.empty?
  end

  def strings(value, where)
    return [value] if value.is_a?(String) && !value.strip.empty?
    return value if value.is_a?(Array) && !value.empty? && value.all? { it.is_a?(String) && !it.strip.empty? }
    fail_at("#{where} must be a string or a non-empty list of strings")
  end

  def fail_at(message) = raise(Gate::Failed, "#{NAME}: #{message}")
end
