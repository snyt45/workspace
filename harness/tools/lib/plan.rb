require_relative "yaml_text"

class Plan
  TEXT_KEYS = %w[title purpose]
  LIST_KEYS = %w[scope spec design]
  TITLE_CHARS = 30
  PURPOSE_SENTENCES = 2
  REFERENCE = %r{\d-\d|/}

  attr_reader :title, :purpose, :scope, :spec, :design, :missing

  def self.read(text) = new(text)

  def self.matches?(glob, path)
    return true if glob == "**"
    return path.start_with?(glob.delete_suffix("**")) if glob.end_with?("/**")
    File.fnmatch?(glob, path, File::FNM_PATHNAME | File::FNM_EXTGLOB)
  end

  def initialize(text)
    data = YamlText.new(text).data
    data = nil unless data.is_a?(Hash)
    @missing = data ? (TEXT_KEYS + LIST_KEYS).reject { valid_key?(it, data[it]) } : ["yaml"]
    data ||= {}
    @missing += wording_problems(data.slice(*TEXT_KEYS - @missing))
    @title = data["title"].to_s.strip
    @purpose = data["purpose"].to_s.strip
    @scope = data["scope"]
    @spec = data["spec"]
    @design = data["design"]
  end

  def valid? = missing.empty?

  def in_scope?(path) = scope.any? { Plan.matches?(it, path) }

  private

  def wording_problems(texts)
    title, purpose = texts.values_at(*TEXT_KEYS).map { it.to_s.strip }
    problems = []
    problems << "title (over #{TITLE_CHARS} chars)" if title.size > TITLE_CHARS
    problems << "purpose (over #{PURPOSE_SENTENCES} sentences)" if purpose.count("。") > PURPOSE_SENTENCES
    texts.each { |key, text| problems << "#{key} (has a plan number, date or path)" if text.match?(REFERENCE) }
    problems
  end

  def valid_key?(key, value)
    TEXT_KEYS.include?(key) ? filled_text?(value) : value.is_a?(Array) && !value.empty? && value.all? { filled_text?(it) }
  end

  def filled_text?(value) = value.is_a?(String) && value.match?(/\S/)
end
