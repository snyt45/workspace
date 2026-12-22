require "open3"
require_relative "../review/added_comments"
require_relative "line"

module TerminalOutput
  Failed = Class.new(StandardError)

  class Check
    LANGUAGES_BY_SUFFIX = {
      ".rb" => :ruby, ".rake" => :ruby,
      ".sh" => :shell, ".bash" => :shell, ".zsh" => :shell,
      ".py" => :python,
      ".js" => :javascript, ".jsx" => :javascript, ".mjs" => :javascript, ".cjs" => :javascript,
      ".ts" => :javascript, ".tsx" => :javascript
    }.freeze
    LANGUAGES_BY_INTERPRETER = {
      "ruby" => :ruby, "sh" => :shell, "bash" => :shell, "zsh" => :shell,
      "python" => :python, "python3" => :python, "node" => :javascript
    }.freeze
    SKIPPED_SEGMENTS = %w[test tests spec specs samples examples docs].freeze

    def initialize(env = ENV)
      @env = env
    end

    def call
      texts = target_paths.to_h { |path| [path, [committed_text(path), current_text(path)]] }
      texts.flat_map { |path, (before, after)| findings_in(path, before, after) }
    end

    private

    def target_paths
      return @env["GATE_FILES"].split("\n").reject(&:empty?).sort if @env.key?("GATE_FILES")
      out, err, status = git("status", "--porcelain", "-z", "--no-renames", "--untracked-files=all")
      raise Failed, "git status failed: #{err.strip.lines.first.to_s.strip}" unless status.success?
      out.split("\0").reject(&:empty?).map { it[3..] }.sort
    end

    def findings_in(path, before, after)
      return [] if skipped_path?(path)
      language = language_of(path, after)
      return [] unless language
      after_lines = AddedComments.lines_of(after)
      AddedComments.added_lines(before, after).filter_map do |number, _|
        added_line = after_lines.fetch(number - 1, "")
        "#{path}:#{number}: #{added_line}" if Line.new(added_line, language).prints_japanese?
      end
    end

    def skipped_path?(path)
      File.basename(path).match?(/_(spec|test)\./) || path.split("/").any? { SKIPPED_SEGMENTS.include?(it) }
    end

    def language_of(path, text)
      suffix = AddedComments.suffix_of(File.basename(path)).downcase
      LANGUAGES_BY_SUFFIX[suffix] || LANGUAGES_BY_INTERPRETER[interpreter_of(text)]
    end

    def interpreter_of(text)
      first = AddedComments.first_line(text)
      return nil unless first.start_with?("#!")
      words = first[2..].strip.split
      name = words.first.to_s
      name = words.drop(1).find { !it.start_with?("-") }.to_s if File.basename(name) == "env"
      File.basename(name)
    end

    def committed_text(path)
      out, _, status = git("show", "HEAD:#{path}")
      status.success? ? out.force_encoding(Encoding::UTF_8).scrub("") : ""
    end

    def current_text(path)
      File.file?(path) && !File.symlink?(path) ? File.read(path, encoding: "UTF-8").scrub("") : ""
    end

    def git(*args) = Open3.capture3("git", *args)
  end
end
