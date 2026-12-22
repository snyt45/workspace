require "json"
require_relative "../lib/ai_answers"

module Review
  class Prompts
    FOLDER = File.join(__dir__, "prompts")
    AGAIN = "<!-- 2回目から -->\n"
    REVIEW_ROLES = %i[first adversarial].freeze
    OUTPUT_RULE = "出力は、下の「出力の形」の JSON Schema に合う JSON だけにする。前置き・説明・コードの囲みは付けない。\n"
    SHARED_RULES = <<~TEXT
      - 「受け持ちの確認項目」が渡された時は、その項目ごとに、反していないかを確かめ、反していれば指摘にする
      - 見つけた指摘は、この1回の答えにすべて並べる。次の回に残さない
      - 指摘が無ければ、空の配列にする
    TEXT
    REVIEW_AGAIN = "\n## 2回目から\n\nこの成果物は、前の回の指摘を受けて直した物。渡すのは、前の回から今までの差分と、前の回からの計画の差分だけ。前の回から変えていない所は指摘しない。\n"

    def initialize(plan:, diff:, items:, round: nil)
      @plan = plan
      @diff = diff
      @items = items
      @round = round
    end

    def role(role, owned, diff: @diff, part: nil)
      assigned = owned.empty? ? "" : "\n## 受け持ちの確認項目\n\n#{owned.map { "- #{it}" }.join("\n")}\n"
      schema = @round && role == :confirm ? AiAnswers::CONFIRM_ROUND : AiAnswers::BY_ROLE.fetch(role)
      plan_section = @round && role != :confirm ? "## 前の回からの計画の差分\n\n#{@round.plan_diff}\n" : "## 計画\n\n#{@plan}\n"
      diff_label = @round && role != :confirm ? "前の回からの差分" : "差分"
      "#{prompt_body(role)}\n#{OUTPUT_RULE}\n## 出力の形\n\n#{JSON.generate(schema)}\n#{assigned}\n#{plan_section}\n## #{diff_label}#{part}\n\n#{diff}\n"
    end

    def confirm(findings)
      previous = @round ? "\n## 前の回の必須の指摘\n\n#{JSON.generate(@round.required)}\n" : ""
      "#{role_prompt_without_owned_items(:confirm)}\n## 確認項目\n\n#{@items.flat_map(&:last).map { "- #{it}" }.join("\n")}\n\n## 指摘\n\n#{JSON.generate(findings)}\n#{previous}"
    end

    def part_of(number, total) = total == 1 ? nil : "（全 #{total} 部のうちの #{number} 部目。残りは別のレビュアーが読む。ほかの部分に関わる点は Read で確かめる）"

    private

    def prompt_body(role)
      text = File.read(File.join(FOLDER, "#{role}.md"), encoding: "UTF-8")
      return review_prompt(text) if REVIEW_ROLES.include?(role)
      first, again = text.split(AGAIN)
      @round && again ? "#{first}#{again}" : first
    end

    def review_prompt(text)
      body = "#{text.chomp}\n#{SHARED_RULES}"
      @round ? "#{body}\n#{REVIEW_AGAIN}" : body
    end

    def role_prompt_without_owned_items(name) = role(name, [])
  end
end
