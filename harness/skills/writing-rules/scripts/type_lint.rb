module Lint
  class TypeLint
    TYPES = File.expand_path("../types", File.dirname(File.realpath(__FILE__)))

    HEADING = /\A[[:space:]]*(#|\*\*|<b>)/

    def initialize(name, kind, text)
      @name = name
      @kind = kind
      @all = text.split(/\r\n|\r|\n/)
    end

    def messages
      missing = required_headings.reject { |word| labels.any? { it.include?(word) } }
      missing.map { "#{@name}: 型 #{@kind} の見出し「#{it}」が無い" } + (@kind == "agenda" ? problem_table_messages : [])
    end

    private

    def label(line) = line.gsub(%r{[#*<>/b[:space:]]}, "")

    def labels = @all.select { it.match?(HEADING) }.map { label(it) }

    def required_headings
      line = File.readlines(File.join(TYPES, "#{@kind}.md"), encoding: "UTF-8").find { it.start_with?("必ず要る見出し:") }
      line ? line.split(":", 2)[1].split(",").map(&:strip).reject(&:empty?) : []
    end

    def problem_table_messages
      problems = @all.each_index.select { label(@all[it]) == "問題" && @all[it].match?(HEADING) }
      without_table = problems.reject do |i|
        @all.drop(i + 1).take_while { !it.match?(HEADING) }.any? { it.match?(/\A[[:space:]]*(\||<table)/) }
      end
      without_table.map { "#{@name}:#{it + 1}: 問題に表が無い: 今の設定か、具体の 1 人で起きることを表にする" }
    end
  end
end
