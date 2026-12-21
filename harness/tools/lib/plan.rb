require_relative "yaml_file"

module Plan
  SHAPE = Shape.record(
    title: Shape::FILLED_TEXT,
    purpose: Shape::FILLED_TEXT,
    scope: Shape.filled_list(Shape::FILLED_TEXT),
    spec: Shape.filled_list(Shape::FILLED_TEXT),
    design: Shape.filled_list(Shape::FILLED_TEXT)
  )
  Result = Struct.new(:title, :purpose, :scope, :spec, :design, :missing, keyword_init: true) do
    def valid? = missing.empty?
  end

  module_function

  def read(text)
    file = YamlFile.read(text, SHAPE)
    return result({}, ["yaml"]) unless file.data.is_a?(Hash)
    result(file.data, Shape.failing_keys(file.data, SHAPE))
  end

  def result(data, missing)
    Result.new(title: data["title"].to_s.strip, purpose: data["purpose"].to_s.strip, scope: data["scope"], spec: data["spec"], design: data["design"], missing: missing)
  end
end
