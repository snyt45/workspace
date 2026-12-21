require "json"

module Shape
  TEXT = { type: "string" }
  WHOLE = { type: "integer" }
  YES_NO = { type: "boolean" }
  FILLED_TEXT = { type: "string", pattern: "\\S" }

  module_function

  def record(**fields) = { type: "object", properties: fields, required: fields.keys }

  def list_of(name, **fields) = record(name => { type: "array", items: record(**fields) })

  def filled_list(items) = { type: "array", minItems: 1, items: items }

  def problems(value, schema) = check(value, plain(schema), [])

  def failing_keys(value, schema)
    paths = problems(value, schema)
    plain(schema).fetch("properties", {}).keys.select { |key| paths.any? { it.first == key } }
  end

  def plain(schema) = JSON.parse(JSON.generate(schema))

  def check(value, schema, path)
    return [path] unless type_ok?(value, schema["type"])
    return [path] if schema["pattern"] && !value.match?(Regexp.new(schema["pattern"]))
    case value
    when Hash then check_hash(value, schema, path)
    when Array then check_array(value, schema, path)
    else []
    end
  end

  def check_hash(value, schema, path)
    missing = schema.fetch("required", []).reject { value.key?(it) }.map { path + [it] }
    inner = schema.fetch("properties", {}).flat_map { |key, sub| value.key?(key) ? check(value[key], sub, path + [key]) : [] }
    missing + inner
  end

  def check_array(value, schema, path)
    return [path] if value.size < schema.fetch("minItems", 0)
    sub = schema["items"]
    sub ? value.each_with_index.flat_map { |item, index| check(item, sub, path + [index]) } : []
  end

  def type_ok?(value, type)
    return true if type.nil?
    Array(type).any? do |name|
      case name
      when "string" then value.is_a?(String)
      when "integer" then value.is_a?(Integer)
      when "boolean" then value == true || value == false
      when "object" then value.is_a?(Hash)
      when "array" then value.is_a?(Array)
      when "null" then value.nil?
      else false
      end
    end
  end
end
