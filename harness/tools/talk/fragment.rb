require_relative "failed"

module Talk
  module Fragment
    def self.read(file)
      raise Failed, "HTML のファイルがありません: #{file}" unless File.file?(file)
      fragment = File.read(file)
      raise Failed, "HTML のファイルが空です: #{file}" if fragment.strip.empty?
      fragment
    end
  end
end
