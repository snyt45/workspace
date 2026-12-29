require "json"
require_relative "text"

module Reply
  class Transcript
    BashRun = Data.define(:command, :output, :failed, :in_turn) do
      def succeeded? = !failed
    end

    def initialize(path)
      @path = path
    end

    # 例: [["mise run test", "[test]okwt5/5"]]（出力は空白を除く）
    def bash_runs
      runs.map { [it.command, Text.without_spaces(it.output)] }
    end

    def runs_in_turn
      runs.select(&:in_turn)
    end

    private

    def runs
      @runs ||= parse
    end

    def parse
      records = File.foreach(@path, encoding: "UTF-8").map { JSON.parse(it, symbolize_names: true) }
      turn_start = records.rindex { turn_end?(it) } || -1
      commands = {}
      found = []
      records.each_with_index do |record, index|
        next unless record in { message: { content: Array => content } }

        content.each do |part|
          case part
          in { type: "tool_use", name: "Bash", id:, input: }
            commands[id] = [input.fetch(:command, ""), index]
          in { type: "tool_result", tool_use_id: } if commands.key?(tool_use_id)
            command, at = commands[tool_use_id]
            found << BashRun.new(command:, output: output_text(part[:content]), failed: part[:is_error] == true, in_turn: at > turn_start)
          else
            next
          end
        end
      end
      found
    end

    def turn_end?(record)
      record[:type] == "system" && record[:subtype] == "turn_duration"
    end

    def output_text(content)
      case content
      in String then content
      in Array then content.grep(Hash).map { it.fetch(:text, "") }.join
      else ""
      end
    end
  end
end
