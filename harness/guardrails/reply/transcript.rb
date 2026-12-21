require "json"
require_relative "text"

module Reply
  class Transcript
    def initialize(path)
      @path = path
    end

    # 例: [["mise run test", "[test]okwt5/5"]]（出力は空白を除く）
    def bash_runs
      commands = {}
      runs = []
      File.foreach(@path, encoding: "UTF-8") do |record_line|
        next unless JSON.parse(record_line, symbolize_names: true) in { message: { content: Array => content } }

        content.each do |part|
          case part
          in { type: "tool_use", name: "Bash", id:, input: }
            commands[id] = input.fetch(:command, "")
          in { type: "tool_result", tool_use_id: } if commands.key?(tool_use_id)
            runs << [commands[tool_use_id], Text.without_spaces(output_text(part[:content]))]
          else
            next
          end
        end
      end
      runs
    end

    private

    def output_text(content)
      case content
      in String then content
      in Array then content.grep(Hash).map { it.fetch(:text, "") }.join
      else ""
      end
    end
  end
end
