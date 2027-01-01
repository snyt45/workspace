require_relative "failed"

module AddedComments
  module_function

  Comment = Data.define(:line, :number, :body)

  TOOL_DIRECTIVE = %r{\A(shellcheck |eslint|prettier-ignore|biome-ignore|@ts-|@type\b|@jsx|istanbul |c8 |<reference |go:|
                       frozen_string_literal:|rubocop:|typed:|type:\ ?ignore|noqa|pylint:|pyright:|mypy:|ruff:|
                       fmt:\ ?(on|off|skip)|coding[:=])}x

  HASH = ["#"]
  SLASH = ["//", "/*", "{/*"]
  DASH = ["--"]
  MARKERS_BY_SUFFIX = {
    ".sh" => HASH, ".bash" => HASH, ".zsh" => HASH, ".py" => HASH, ".rb" => HASH, ".rake" => HASH,
    ".js" => SLASH, ".jsx" => SLASH, ".mjs" => SLASH, ".cjs" => SLASH, ".ts" => SLASH, ".tsx" => SLASH,
    ".go" => SLASH, ".rs" => SLASH, ".swift" => SLASH,
    ".lua" => DASH
  }.freeze
  MARKERS_BY_INTERPRETER = {
    "sh" => HASH, "bash" => HASH, "zsh" => HASH, "python" => HASH, "python3" => HASH, "ruby" => HASH, "node" => SLASH
  }.freeze
  SHEBANG = "#!"
  INTERPOLATION = '#{'
  BODY_START = %r{\A[#/*\- ]+}

  SCHEMA_START = "# == Schema Information"
  # 例: "#"、"# Table name: users"、"# Indexes"、"#  name(名前)  :string  not null"、"#  index_users_on_name  (name)"
  SCHEMA_LINE = /\A(\#\z|\#\ (Table|Database)\ name:\ |\#\ (Indexes|Foreign\ Keys)\z|
                    \#\ \ \S.*?\ +:[a-z][a-z0-9_.]*(\([\d,\ ]*\))?(\ {2}|\z)|\#\ \ \S+\ {2,}\()/x

  def added(before, after, path)
    markers = markers_for(path, first_line(after))
    schema = schema_line_numbers(after)
    added_lines(before, after).filter_map do |number, line|
      next if schema.include?(number)
      body = comment_body(line, markers)
      Comment.new(line, number, body) if body
    end
  end

  def tool_directive?(comment) = TOOL_DIRECTIVE.match?(comment.body)

  def schema_line_numbers(text)
    inside = false
    lines_of(text).each.with_index(1).filter_map do |line, number|
      stripped = strip_indent(line)
      inside = stripped == SCHEMA_START || (inside && SCHEMA_LINE.match?(stripped))
      number if inside
    end.to_set
  end

  def markers_for(path, first_line)
    suffix = suffix_of(File.basename(path))
    return MARKERS_BY_SUFFIX.fetch(suffix, []) unless suffix.empty?
    return [] unless first_line.start_with?(SHEBANG)
    MARKERS_BY_INTERPRETER.fetch(interpreter_of(first_line), [])
  end

  def interpreter_of(shebang)
    program, *arguments = shebang.delete_prefix(SHEBANG).split
    name = File.basename(program.to_s)
    name == "env" ? File.basename(arguments.find { !it.match?(/\A-|=/) }.to_s) : name
  end

  # 例: a.rb → .rb、a.tar.gz → .gz、a. → .、.gitconfig → ""、..rb → ""、wt → ""
  def suffix_of(name)
    stem = name.sub(/\A\.+/, "")
    dot = stem.rindex(".")
    dot ? stem[dot..] : ""
  end

  def first_line(text) = text[/\A[^\n]*/]

  # 例: before "x\n  # a" after "# a\n# a\n  b" → [[2, "# a"], [3, "b"]]
  def added_lines(before, after)
    remaining = counts_ignoring_indent(before)
    lines_of(after).each_with_index.filter_map do |line, index|
      key = strip_indent(line)
      next if key.empty?
      if remaining[key].positive?
        remaining[key] -= 1
        next
      end
      [index + 1, key]
    end
  end

  def counts_ignoring_indent(text)
    lines_of(text).each_with_object(Hash.new(0)) { |line, counts| counts[strip_indent(line)] += 1 }
  end

  def lines_of(text) = text.split(/\r\n|\n|\r/)

  def strip_indent(line) = line.gsub(/\A[[:space:]]+|[[:space:]]+\z/, "")

  def comment_body(line, markers)
    marker = markers.find { line.start_with?(it) }
    return nil if marker.nil? || line.start_with?(SHEBANG)
    return nil if marker == "#" && line.start_with?(INTERPOLATION)
    line[marker.size..].sub(BODY_START, "")
  end
end

class Gate::Comments
  def initialize(change) = @change = change

  def call
    texts = @change.paths.to_h { [it, [@change.before(it), @change.after(it)]] }
    moved = texts.values.flat_map { |before, after| AddedComments.added_lines(after, before).map(&:last) }.tally
    texts.flat_map do |path, (before, after)|
      added = AddedComments.added(before, after, path).reject { AddedComments.tool_directive?(it) }
      added.reject { moved[it.line].to_i.positive? && (moved[it.line] -= 1) }.map { "#{path}:#{it.number}（#{it.line}）" }
    end
  end
end
