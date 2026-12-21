require "yaml"
require_relative "shape"

module YamlFile
  Result = Struct.new(:data, :problems, keyword_init: true) do
    def valid? = problems.empty?
  end

  YAML_UNREADABLE = [["yaml"]]

  module_function

  def read(text, schema)
    data = YAML.safe_load(text)
    Result.new(data: data, problems: Shape.problems(data, schema))
  rescue Psych::Exception
    Result.new(data: nil, problems: YAML_UNREADABLE)
  end

  def describe(path) = path.each_with_index.map { |part, i| part.is_a?(Integer) ? "[#{part}]" : "#{'.' unless i.zero?}#{part}" }.join
end
