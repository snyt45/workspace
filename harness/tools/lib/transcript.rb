require "json"

class Transcript
  BashRun = Data.define(:command, :output, :failed, :in_turn, :at) do
    def succeeded? = !failed
  end

  def initialize(path)
    @path = path
  end

  def runs_in_turn
    runs.select(&:in_turn)
  end

  def runs_since_incoming
    boundary = last_incoming_index
    runs.select { it.at > boundary }
  end

  private

  def runs
    @runs ||= parse
  end

  def records
    @records ||= File.foreach(@path, encoding: "UTF-8").map { JSON.parse(it, symbolize_names: true) }
  end

  def parse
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
          found << BashRun.new(command:, output: output_text(part[:content]), failed: part[:is_error] == true, in_turn: at > turn_start, at:)
        else
          next
        end
      end
    end
    found
  end

  def last_incoming_index
    @last_incoming_index = records.rindex { incoming?(it) } || -1 unless defined?(@last_incoming_index)
    @last_incoming_index
  end

  def incoming?(record)
    case record[:type]
    when "attachment"
      queued = record[:attachment]
      queued.is_a?(Hash) && queued[:type] == "queued_command" && queued.dig(:origin, :kind) == "human"
    when "user"
      return false if record[:isMeta] || record[:isSidechain] || record[:isCompactSummary]

      kind = record.dig(:origin, :kind)
      return false if kind && kind != "human"

      content = record.dig(:message, :content)
      return false if content.is_a?(Array) && content.any? { it.is_a?(Hash) && it[:type] == "tool_result" }

      text = content.is_a?(String) ? content : Array(content).grep(Hash).filter_map { it[:text] }.join
      !text.match?(/\A(?:Stop hook feedback|【hook |【guardrails\/)/)
    else
      false
    end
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
