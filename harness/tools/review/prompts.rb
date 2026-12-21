require "json"
require_relative "../lib/ai_answers"

module Review
  class Prompts
    FOLDER = File.join(__dir__, "prompts")

    def initialize(plan:, diff:, items:, checks:)
      @plan = plan
      @diff = diff
      @items = items
      @checks = checks
    end

    def role(role, owned)
      assigned = owned.empty? ? "" : "\n## 受け持ちの確認項目\n\n#{owned.map { "- #{it}" }.join("\n")}\n"
      "#{File.read(File.join(FOLDER, "#{role}.md"))}\n## 出力の形\n\n#{JSON.generate(AiAnswers::BY_ROLE.fetch(role))}\n#{assigned}\n## 計画\n\n#{@plan}\n\n## 差分\n\n#{@diff}\n"
    end

    def confirm(findings)
      "#{role_prompt_without_owned_items(:confirm)}\n## 確認項目\n\n#{@items.flat_map(&:last).map { "- #{it}" }.join("\n")}\n\n## 指摘\n\n#{JSON.generate(findings)}\n"
    end

    def judge(findings)
      passed = @checks.empty? ? "" : "\n## 成功した検査\n\n#{@checks.map { "- #{it}" }.join("\n")}\n"
      listed = @items.flat_map { |criterion, names| names.map { "- #{JSON.generate('criterion' => criterion, 'item' => it)}" } }
      "#{role_prompt_without_owned_items(:judge)}#{passed}\n## 確認項目\n\n#{listed.join("\n")}\n\n## 指摘\n\n#{JSON.generate(findings)}\n"
    end

    private

    def role_prompt_without_owned_items(name) = role(name, [])
  end
end
