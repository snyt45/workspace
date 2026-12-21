require_relative "../../tools/review/added_comments"

module Comment
  class Change
    attr_reader :path, :session_id

    def self.from_hook(hook)
      session_id = hook[:session_id]
      case hook
      in { tool_name: "Edit", tool_input: { file_path:, old_string:, new_string: } }
        new(path: file_path, session_id:, before: old_string, after: new_string, first_line: first_line_on_disk(file_path))
      in { tool_input: { file_path:, content: } }
        original = hook.dig(:tool_response, :originalFile) || ""
        new(path: file_path, session_id:, before: original, after: content, first_line: AddedComments.first_line(content))
      end
    end

    def self.first_line_on_disk(path)
      return "" unless File.file?(path)
      AddedComments.first_line(File.open(path, encoding: "UTF-8", &:gets).to_s.scrub(""))
    end

    def initialize(path:, session_id:, before:, after:, first_line:)
      @path = path
      @session_id = session_id
      @before = before
      @after = after
      @first_line = first_line
    end

    def added_comments
      @added_comments ||= AddedComments.added(@before, @after, @path, first_line: @first_line)
    end
  end
end
