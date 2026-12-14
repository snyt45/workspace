#!/opt/homebrew/opt/ruby/bin/ruby
require "json"
require "open3"

module Shapes
  USAGE = <<~TEXT
    shapes.rb - list the shape of every function in the files
    usage: shapes.rb <file>...

    Prints one tab-separated line per function: file, name, line, lines, depth, positional.
    Counts with ast-grep; the languages are the rows of Shapes::LANGUAGES.
  TEXT

  Language = Data.define(:grammar, :suffixes, :interpreters, :functions, :assigned_to, :positional, :nesting, :skipped)
  Shape = Data.define(:name, :line, :lines, :depth, :positional)
  Node = Data.define(:rule, :from, :to, :line, :last_line, :name) do
    def contains?(other) = from <= other.from && other.to <= to
    def span = to - from
  end

  TYPESCRIPT = Language.new(
    skipped: [],
    grammar: "typescript", suffixes: %w[.ts .mts .cts], interpreters: %w[],
    functions: %w[function_declaration generator_function_declaration method_definition arrow_function function_expression],
    assigned_to: { "variable_declarator" => "name", "public_field_definition" => "name", "pair" => "key" },
    positional: [
      { any: [{ kind: "required_parameter", not: { has: { kind: "rest_pattern" } } }, { kind: "optional_parameter" }],
        inside: { kind: "formal_parameters" } },
      { kind: "identifier", inside: { kind: "arrow_function", field: "parameter" } }
    ],
    nesting: [{ kind: "if_statement", not: { inside: { kind: "else_clause" } } },
              *%w[for_statement for_in_statement while_statement do_statement switch_statement try_statement
                  arrow_function function_expression].map { { kind: it } }]
  )

  LANGUAGES = [
    Language.new(
      skipped: [], grammar: "ruby", suffixes: %w[.rb .rake], interpreters: %w[ruby],
      functions: %w[method singleton_method],
      assigned_to: {},
      positional: [{ any: %w[identifier optional_parameter destructured_parameter].map { { kind: it } },
                     inside: { kind: "method_parameters" } }],
      nesting: %w[if unless while until for case case_match begin do_block block lambda].map { { kind: it } }
    ),
    TYPESCRIPT,
    TYPESCRIPT.with(grammar: "tsx", suffixes: %w[.tsx], skipped: %w[jsx_element jsx_self_closing_element])
  ]

  module_function

  def language_for(path, first_line)
    suffix = File.extname(path)
    return LANGUAGES.find { it.suffixes.include?(suffix) } unless suffix.empty?
    interpreter = first_line[/\A#!\s*(\S+)(?:\s+(\S+))?/] && [$2, $1].compact.first.to_s.split("/").last
    LANGUAGES.find { it.interpreters.include?(interpreter) }
  end

  def of(path, source)
    language = language_for(path, source[/\A[^\n]*/])
    return nil unless language
    nodes = scan(language, source)
    functions = nodes.select { it.rule == "function" }
    names = nodes.select { it.rule.start_with?("name") }.to_h { [[it.from, it.to], it.name] }
    parameters = nodes.select { it.rule == "positional" }
    nesting = nodes.select { it.rule == "nesting" }
    skipped = nodes.select { it.rule == "skipped" }
    functions.map do |function|
      Shape.new(name: names.fetch([function.from, function.to], "(anonymous)"),
                line: function.line + 1,
                lines: counted_lines(function, skipped),
                depth: depth_in(function, nesting),
                positional: parameters.count { innermost(functions, it) == function })
    end
  end

  def counted_lines(function, skipped)
    own = (function.line..function.last_line).to_a
    inside = skipped.select { function.contains?(it) }.flat_map { (it.line..it.last_line).to_a }
    (own - inside).size
  end

  def depth_in(function, nesting)
    inner = nesting.select { function.contains?(it) && [it.from, it.to] != [function.from, function.to] }
    inner.map { |node| inner.count { it.contains?(node) } }.max || 0
  end

  def innermost(functions, node) = functions.select { it.contains?(node) }.min_by(&:span)

  def scan(language, source)
    out, err, status = Open3.capture3("ast-grep", "scan", "--stdin", "--json=compact", "--inline-rules", rules_for(language),
                                      stdin_data: source)
    raise "ast-grep failed: #{err.strip}" unless status.success?
    JSON.parse(out).map do |match|
      range = match["range"]
      Node.new(rule: match["ruleId"], from: range["byteOffset"]["start"], to: range["byteOffset"]["end"],
               line: range["start"]["line"], last_line: range["end"]["line"],
               name: match.dig("metaVariables", "single", "NAME", "text"))
    end
  end

  def rules_for(language)
    functions = { any: language.functions.map { { kind: it } } }
    assigned = language.assigned_to.each_with_index.map do |(kind, field), index|
      { id: "name-assigned-#{index}", rule: functions.merge(inside: { kind:, has: { field:, pattern: "$NAME" } }) }
    end
    [
      { id: "function", rule: functions },
      { id: "name", rule: functions.merge(has: { field: "name", pattern: "$NAME" }) },
      *assigned,
      { id: "positional", rule: { any: language.positional } },
      { id: "nesting", rule: { any: language.nesting } },
      *(language.skipped.empty? ? [] : [{ id: "skipped", rule: { any: language.skipped.map { { kind: it } } } }])
    ].map { JSON.generate(it.merge(language: language.grammar)) }.join("\n---\n")
  end

  def main(args)
    return puts(USAGE) if args.empty? || ["-h", "--help"].include?(args.first)
    args.each do |path|
      shapes = of(path, File.read(path, encoding: "UTF-8").scrub("")) or next
      shapes.each { puts [path, it.name, it.line, it.lines, it.depth, it.positional].join("\t") }
    end
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    Shapes.main(ARGV)
  rescue => e
    warn "shapes.rb: #{e.message}"
    exit 1
  end
end
