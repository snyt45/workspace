require "json"
require "open3"

module Confidential
  class ActionScan
    SCAN = File.join(__dir__, "scan")
    DEFAULT_BASES = %w[origin/HEAD origin/main origin/master main master].freeze
    Finding = Data.define(:kind, :key, :text)

    def initialize(action, notes)
      @action = action
      @notes = notes
    end

    def call
      return [] unless root
      scan_args ? scan(scan_args) : []
    end

    private

    def root
      return unless File.directory?(@action.dir)

      @root ||= git("-C", @action.dir, "rev-parse", "--show-toplevel")
    end

    def scan_args
      return [@action.all ? "tracked" : "staged"] unless @action.kind == :push
      return ["range", push_range] if push_range

      @notes << "no base to compare the push with (upstream or default branch), so it was passed unchecked"
      nil
    end

    def push_range
      @push_range ||= upstream_range || default_base_range
    end

    def upstream_range
      upstream = git("-C", root, "rev-parse", "--abbrev-ref", "@{upstream}")
      "#{upstream}..HEAD" if upstream
    end

    def default_base_range
      base = DEFAULT_BASES.find { git("-C", root, "rev-parse", "--verify", "--quiet", it) }
      "#{base}..HEAD" if base
    end

    def scan(args)
      out, err, = Open3.capture3(SCAN, *args, chdir: root)
      @notes.concat(err.lines(chomp: true).reject(&:empty?))
      out.lines.map { JSON.parse(it) }.map { Finding.new(it["kind"].to_sym, it["key"], "- #{it['text']}") }
    end

    def git(*args)
      out, _, status = Open3.capture3("git", *args)
      status.success? ? out.strip : nil
    end
  end
end
