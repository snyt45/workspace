require_relative "blob_hash_lines"
require_relative "report"
require_relative "secrets"
require_relative "internal_words"

module Confidential
  class Scan
    EXTRA_PATH = [File.join(Dir.home, ".local/share/mise/shims"), "/opt/homebrew/bin"].join(":")

    def initialize(root) = @root = root

    def call(mode, *targets)
      ENV["PATH"] = [ENV["PATH"], EXTRA_PATH].compact.join(":")
      targets = targets.map { File.expand_path(it) }.select { File.file?(it) } if mode == "files"
      Report.new.tap do |report|
        [Secrets, InternalWords].each { it.new(mode, targets, @root, report).call }
        report.findings.reject! { hash_lines.include?(it) }
      end
    end

    private

    def hash_lines = @hash_lines ||= BlobHashLines.new(@root)
  end
end
