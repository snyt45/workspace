require_relative "../../tools/lib/added_comments"

module Comment
  class Change
    attr_reader :path

    def self.from_hook(hook)
      case hook
      in { tool_name: "Edit", tool_input: { file_path:, old_string:, new_string: } }
        new(path: file_path, before: old_string, after: new_string, file_text: text_on_disk(file_path))
      in { tool_input: { file_path:, content: } }
        original = hook.dig(:tool_response, :originalFile) || ""
        new(path: file_path, before: original, after: content)
      end
    end

    def self.text_on_disk(path)
      File.file?(path) ? File.read(path, encoding: "UTF-8").scrub("") : ""
    end

    def initialize(path:, before:, after:, file_text: nil)
      @path = path
      @before = before
      @after = after
      @file_text = file_text
    end

    def added_comments
      @added_comments ||= AddedComments.added(@before, @after, @path, file_text: @file_text)
    end
  end
end
