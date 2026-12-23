module AddedComments
  module_function

  Comment = Data.define(:line, :number, :body)

  LABEL_PREFIXES = {
    "理由" => /\A理由[:：]/,
    "例" => /\A例[:：]/
  }.freeze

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

  def added(before, after, path, first_line: first_line(after))
    markers = markers_for(path, first_line)
    added_lines(before, after).filter_map do |number, line|
      body = comment_body(line, markers)
      Comment.new(line, number, body) if body
    end
  end

  def labeled?(body) = LABEL_PREFIXES.each_value.any? { it.match?(body) }

  def plain?(comment) = !labeled?(comment.body) && !TOOL_DIRECTIVE.match?(comment.body)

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
