require "json"
require "tempfile"

module Review
  class Previous
    attr_reader :required

    def initialize(round, plan)
      @round = round
      @plan = plan
      ids = round.fetch("decisions").select { it["required"] }.map { it["finding"] }
      @required = round.fetch("findings").select { ids.include?(it["id"]) }
    end

    def tree = @round.fetch("tree")
    def plan_text = @round.fetch("plan")
    def nothing_to_ask? = @required.empty? && plan_text == @plan.text

    def rechecked(answers)
      @required.map do |finding|
        answer = answers.grep(Hash).find { it["finding"] == finding["id"] } || { "reason" => "no answer from the AI" }
        { "finding" => finding["id"], **finding.except("id"), "fixed" => answer["fixed"] == true, "reason" => answer["reason"].to_s }
      end
    end

    def prompt_section = "\n## 前の回の必須の指摘\n\n#{JSON.generate(@required)}\n"

    def plan_diff
      Dir.mktmpdir("plan-diff") do |dir|
        files = { "before" => plan_text, "now" => @plan.text }.map { |name, text| File.join(dir, name).tap { File.write(it, text) } }
        out, = Open3.capture2("git", "diff", "--no-index", "--no-color", *files)
        out.force_encoding("UTF-8").lines.drop_while { !it.start_with?("@@") }.join.then { it.empty? ? "差分は無い\n" : it }
      end
    end
  end
end
