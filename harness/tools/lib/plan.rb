require "yaml"

class Plan
  TEXT_KEYS = %w[title purpose]
  LIST_KEYS = %w[scope spec design]
  FIXES_KEY = "fixes"
  TITLE_CHARS = 30
  PURPOSE_SENTENCES = 2
  REFERENCE = %r{\d-\d|/}
  POINTING_WORDS = /その(?!まま)|それ(?!ぞれ)/

  attr_reader :text, :title, :purpose, :scope, :spec, :design, :fixes, :missing

  def self.read(text) = new(text)

  def self.matches?(glob, path)
    return true if glob == "**"
    return path.start_with?(glob.delete_suffix("**")) if glob.end_with?("/**")
    File.fnmatch?(glob, path, File::FNM_PATHNAME | File::FNM_EXTGLOB)
  end

  def initialize(text)
    @text = text
    data = yaml_of(text)
    @missing = data ? (TEXT_KEYS + LIST_KEYS).reject { valid_key?(it, data[it]) } : ["yaml"]
    data ||= {}
    @fixes = fixes_of(data)
    @missing << "fixes (quote the hash)" if @fixes.nil?
    @fixes ||= []
    @missing += wording_problems(data.slice(*TEXT_KEYS - @missing), data["spec"])
    @title = data["title"].to_s.strip
    @purpose = data["purpose"].to_s.strip
    @scope = data["scope"]
    @spec = data["spec"]
    @design = data["design"]
  end

  def valid? = missing.empty?

  def promise = [title, purpose, spec]

  def in_scope?(path) = scope.any? { Plan.matches?(it, path) }

  private

  def yaml_of(text)
    data = YAML.safe_load(text)
    data if data.is_a?(Hash)
  rescue Psych::Exception
    nil
  end

  def fixes_of(data)
    return [] unless data.key?(FIXES_KEY)
    value = data[FIXES_KEY]
    return [value] if filled_text?(value)
    value if value.is_a?(Array) && !value.empty? && value.all? { filled_text?(it) }
  end

  def wording_problems(texts, spec)
    title, purpose = texts.values_at(*TEXT_KEYS).map { it.to_s.strip }
    problems = []
    problems << "title (over #{TITLE_CHARS} chars)" if title.size > TITLE_CHARS
    problems << "purpose (over #{PURPOSE_SENTENCES} sentences)" if purpose.count("。") > PURPOSE_SENTENCES
    texts.each { |key, text| problems << "#{key} (has a plan number, date or path)" if text.match?(REFERENCE) }
    spec.grep(String).each.with_index(1) do |sentence, number|
      word = sentence[POINTING_WORDS]
      problems << "spec #{number} (has a pointing word: #{word})" if word
    end if spec.is_a?(Array)
    problems
  end

  def valid_key?(key, value)
    TEXT_KEYS.include?(key) ? filled_text?(value) : value.is_a?(Array) && !value.empty? && value.all? { filled_text?(it) }
  end

  def filled_text?(value) = value.is_a?(String) && value.match?(/\S/)
end
