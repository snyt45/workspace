require "open3"

module Reply
  class Writer
    TALK = File.expand_path("../../tools/talk/talk", __dir__)

    def call(text)
      _, err, status = Open3.capture3(TALK, "--from-reply", stdin_data: text)
      return nil if status.success?
      message = err.strip
      message.empty? ? "talk が報告を書けませんでした" : message.sub(/\Atalk: /, "")
    rescue SystemCallError => e
      "talk を打てません: #{e.message}"
    end
  end
end
