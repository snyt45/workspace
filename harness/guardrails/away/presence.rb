require "json"
require "open3"
require "time"

class Presence
  AWAY_AFTER = 10 * 60

  def initialize(hook, now: Time.now)
    @hook = hook
    @now = now
  end

  def away?
    idle = idle_seconds
    return false if idle.nil? || idle < AWAY_AFTER
    return true if worker?

    spoken = last_speech
    spoken == :unreadable ? false : spoken.nil? || @now - spoken >= AWAY_AFTER
  end

  private

  def worker?
    require_relative "../../tools/gate/label"
    Gate::WorkerTerminal.new.worker?
  end

  def idle_seconds
    out, status = Open3.capture2("ioreg", "-c", "IOHIDSystem", err: File::NULL)
    ns = status.success? ? out[/"HIDIdleTime"\s*=\s*(\d+)/, 1] : nil
    ns && ns.to_i / 1_000_000_000.0
  rescue StandardError
    nil
  end

  def last_speech
    path = @hook[:transcript_path].to_s
    return :unreadable if path.empty? || !File.file?(path)

    latest = nil
    asked = []
    File.foreach(path, encoding: "UTF-8") do |line|
      record = JSON.parse(line) unless line.strip.empty?
      next unless record
      if record["type"] == "assistant"
        asked.concat(ask_ids(record["message"]))
      elsif %w[user attachment].include?(record["type"]) && speech?(record, asked)
        at = Time.iso8601(record["timestamp"].to_s)
        latest = at if latest.nil? || at > latest
      end
    end
    latest
  rescue StandardError
    :unreadable
  end

  def ask_ids(message)
    Array(message.is_a?(Hash) ? message["content"] : nil).filter_map do |part|
      part["id"] if part.is_a?(Hash) && part["type"] == "tool_use" && part["name"] == "AskUserQuestion"
    end
  end

  def speech?(record, asked)
    if record["type"] == "attachment"
      meta = record["attachment"]
      return meta.is_a?(Hash) && meta["type"] == "queued_command" &&
             typed_by_user?(meta, meta["prompt"].to_s)
    end

    content = record.dig("message", "content")
    text = content.to_s
    if content.is_a?(Array)
      results = content.grep(Hash).select { it["type"] == "tool_result" }
      return results.any? { asked.include?(it["tool_use_id"]) } unless results.empty?

      text = content.grep(Hash).filter_map { it["text"] if it["type"] == "text" }.join
    end
    record["isMeta"] != true && typed_by_user?(record, text)
  end

  def typed_by_user?(source, text) = source.dig("origin", "kind") == "human" && !text.match?(/<hc[ >]/)
end
