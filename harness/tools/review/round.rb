require "json"
require "open3"
require "tempfile"
require_relative "diff"
require_relative "failed"

module Review
  class Round
    attr_reader :required, :diff

    def initialize(file, plan:, gate_files:)
      data = JSON.parse(File.read(file, encoding: "UTF-8"))
      @previous_plan = data.fetch("plan")
      @plan = plan
      @required = required_of(data)
      raise KeyError unless data["tree"].is_a?(String)
      @diff = Diff.new(data["tree"], gate_files, from_tree: true)
    rescue JSON::ParserError, KeyError, TypeError, NoMethodError
      raise Failed, "not a previous result: #{file}"
    end

    def nothing_to_ask? = @required.empty? && @plan == @previous_plan && @diff.text.strip.empty?

    def changed_line?(file, line)
      path = file.to_s.delete_prefix("./")
      added = @diff.added_lines
      added.key?(path) && added[path].key?(line)
    end

    def plan_diff
      @plan_diff ||= Tempfile.create("plan-before") do |before|
        Tempfile.create("plan-now") do |now|
          before.write(@previous_plan)
          now.write(@plan)
          [before, now].each(&:flush)
          out, = Open3.capture2("git", "diff", "--no-index", "--no-color", before.path, now.path)
          body = out.force_encoding("UTF-8").lines.drop_while { !it.start_with?("@@") }.join
          body.empty? ? "差分は無い\n" : body
        end
      end
    end

    private

    def required_of(data)
      ids = data.fetch("decisions").select { it["required"] }.map { it["finding"] }
      data.fetch("findings").select { ids.include?(it["id"]) }
    end
  end
end
