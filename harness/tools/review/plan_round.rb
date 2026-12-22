require "json"
require "open3"
require "tempfile"
require_relative "../lib/plan"
require_relative "failed"

module Review
  class PlanRound
    LIST_FIELDS = { "scope" => %w[範囲 scope], "spec" => %w[仕様 spec], "design" => %w[設計方針 設計 design] }
    READABLE_PLACE = /\A\s*(#{LIST_FIELDS.values.flatten.join('|')})\s*(\d+)\s*\z/

    def initialize(file, plan_text)
      data = JSON.parse(File.read(file, encoding: "UTF-8"))
      @previous_text = data.fetch("plan")
      required_ids = data.fetch("decisions").select { it["required"] }.map { it["finding"] }
      @required = data.fetch("findings").select { required_ids.include?(it["id"]) }
      @text = plan_text
    rescue JSON::ParserError, KeyError, TypeError, NoMethodError
      raise Failed, "not a previous result: #{file}"
    end

    attr_reader :required

    def nothing_to_ask? = @required.empty? && @text == @previous_text

    def prompt_section = "\n## 前の回からの計画の差分\n\n#{diff}\n## 前の回の必須の指摘\n\n#{JSON.generate(@required)}\n"

    def unchanged?(place)
      name, number = place.match(READABLE_PLACE)&.captures
      return false unless name
      key = LIST_FIELDS.find { |_, names| names.include?(name) }.first
      return false unless number.to_i.positive? && (bullet = Array(Plan.read(@text).public_send(key))[number.to_i - 1])
      Array(Plan.read(@previous_text).public_send(key)).include?(bullet)
    end

    private

    def diff
      Tempfile.create("plan-before") do |before|
        Tempfile.create("plan-now") do |now|
          before.write(@previous_text)
          now.write(@text)
          [before, now].each(&:flush)
          out, = Open3.capture2("git", "diff", "--no-index", "--no-color", before.path, now.path)
          out.force_encoding("UTF-8").lines.drop_while { !it.start_with?("@@") }.join.then { it.empty? ? "差分は無い\n" : it }
        end
      end
    end
  end
end
