require "open3"
require_relative "../lib/added_comments"

module Review
  class CommentCheck
    USAGE = <<~TEXT
      check-comments - list the comments added since HEAD in this folder's git changes
      usage: check-comments
        prints "<file>:<line>（<comment>）" to stderr for each added comment, and exits 1. prints nothing and exits 0 if there are none.
        looks at every file that differs from HEAD (new files too), or only the files listed in the environment variable GATE_FILES (one per line) if it is set. moved lines and indent-only changes are not added comments.
        comments that start with 理由: or 例:, shebangs and tool directives (eslint, rubocop:, noqa ...) are not listed.
    TEXT

    USAGE_LINE = "check-comments: usage: check-comments (check-comments --help)"

    def initialize(args, env: ENV)
      @args = args
      @env = env
    end

    def call
      return show_usage if ["-h", "--help"].include?(@args.first)
      return wrong_usage unless @args.empty?
      found = added_comments(target_paths)
      found.each { warn it }
      found.empty? ? 0 : 1
    end

    private

    def show_usage
      puts USAGE
      0
    end

    def wrong_usage
      warn USAGE_LINE
      1
    end

    def target_paths = @env.key?("GATE_FILES") ? @env["GATE_FILES"].split("\n").reject(&:empty?).sort : changed_paths

    def changed_paths
      out, _, = git("status", "--porcelain", "-z", "--no-renames", "--untracked-files=all")
      out.split("\0").reject(&:empty?).map { it[3..] }.sort
    end

    def added_comments(paths)
      texts = paths.to_h { [it, [committed_text(it), current_text(it)]] }
      moved = moved_line_counts(texts)
      paths.flat_map do |path|
        added = AddedComments.added(*texts.fetch(path), path).select { AddedComments.plain?(it) }
        added.reject { moved[it.line].positive? && (moved[it.line] -= 1) }.map { "#{path}:#{it.number}（#{it.line}）" }
      end
    end

    def moved_line_counts(texts)
      moved = Hash.new(0)
      texts.each_value { |before, after| AddedComments.added_lines(after, before).each { |_, line| moved[line] += 1 } }
      moved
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
