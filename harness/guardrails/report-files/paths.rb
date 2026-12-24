require "open3"

module ReportFiles
  class Paths
    DELIMITERS = /[\s　"'`()\[\]（）「」『』【】、。，,;；：:！？!?．]+/
    IGNORED = /[<>*{}…$]|\.\.\./
    JAPANESE_PREFIX = /\A[\p{Han}\p{Hiragana}\p{Katakana}ー々]+/
    EDGE_STARS = [/\A\*{2,}(?!\/)|\A\*{2,}(?=.*\*\*\z)/, /\*{2,}\z/].freeze
    JAPANESE_SUFFIX = /(?<=\.md|\.html)[\p{Han}\p{Hiragana}\p{Katakana}ー々].*\z/
    TRAILING_DOTS = /[.．]+\z/
    DOCUMENT = /\.(?:md|html)\z/

    def initialize(cwd:)
      @cwd = cwd
    end

    def missing_in(text)
      candidates(text).reject { |path| exists?(path) }
    end

    def candidates(text)
      text.split(DELIMITERS).filter_map { |word| path_from(word) }.uniq
    end

    private

    def path_from(word)
      path = normalize(word)
      return unless path.start_with?("/", "~/", "docs/plans/")
      return if path.start_with?("//")
      return if path.match?(IGNORED)
      return unless path.match?(DOCUMENT)

      path
    end

    def normalize(word)
      loop do
        before = word
        EDGE_STARS.each { |pattern| word = word.sub(pattern, "") }
        word = drop_japanese_prefix(word)
        word = word.sub(JAPANESE_SUFFIX, "")
        word = word.sub(TRAILING_DOTS, "")
        break word if word == before
      end
    end

    def drop_japanese_prefix(word)
      rest = word.sub(JAPANESE_PREFIX, "")
      return word if rest.start_with?("/") && !File.directory?("/#{rest.split("/")[1]}")

      rest
    end

    def exists?(path)
      if path.start_with?("docs/plans/")
        roots.any? { |root| File.exist?(File.join(root, path)) }
      else
        File.exist?(File.expand_path(path))
      end
    end

    def roots
      [@cwd, worktree_root, main_root].compact.uniq
    end

    def worktree_root
      git_directory("--show-toplevel")
    end

    def main_root
      common_dir = git_directory("--path-format=absolute", "--git-common-dir")
      File.dirname(common_dir) if common_dir
    end

    def git_directory(*arguments)
      output, status = Open3.capture2(
        "git", "-C", @cwd, "rev-parse", *arguments,
        err: File::NULL
      )
      output.strip if status.success?
    rescue SystemCallError
      nil
    end
  end
end
