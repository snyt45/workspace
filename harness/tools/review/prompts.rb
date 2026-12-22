require "json"

module Review
  class Prompts
    FOLDER = File.join(__dir__, "prompts")
    AGAIN = "<!-- 2回目から -->\n"
    OUTPUT_RULE = "出力は、下の「出力の形」の JSON Schema に合う JSON だけにする。前置き・説明・コードの囲みは付けない。\n"
    SHARED_RULES = <<~TEXT
      - 「受け持ちの確認項目」が渡された時は、その項目ごとに、反していないかを確かめ、反していれば指摘にする
      - 見つけた指摘は、この1回の答えにすべて並べる。次の回に残さない
      - 指摘が無ければ、空の配列にする
      - 好みは書かない
      - 1つの指摘に書く場所は 1 つにする。本文で触れた別のファイルの穴（テストの穴など）は、別の指摘としてそのファイルと行を書く
    TEXT
    REVIEW_AGAIN = "\n## 2回目から\n\nこの成果物は、前の回の指摘を受けて直した物。渡すのは、前の回から今までの差分と、前の回からの計画の差分だけ。前の回から変えていない所は指摘しない。\n"

    def initialize(plan:, change:, criteria:, previous:)
      @plan, @change, @criteria, @previous = plan, change, criteria, previous
    end

    def reader(role, diff, part, schema)
      plan, since = @previous ? ["## 前の回からの計画の差分\n\n#{@previous.plan_diff}", "前の回からの"] : ["## 計画\n\n#{@plan.text}", ""]
      sections(File.read(File.join(FOLDER, "#{role}.md"), encoding: "UTF-8") + SHARED_RULES + (@previous ? REVIEW_AGAIN : ""), schema,
               "## 受け持ちの確認項目\n\n#{bullets(@criteria.of(role))}", plan, "## #{since}差分#{part}\n\n#{diff}")
    end

    def confirm(findings, schema)
      sections(self.class.body("confirm", @previous), schema, "## 計画\n\n#{@plan.text}", "## 差分\n\n#{@change.diff}",
               "## 確認項目\n\n#{bullets(@criteria.all)}", "## 指摘\n\n#{JSON.generate(findings)}\n#{@previous&.prompt_section}")
    end

    def self.body(name, previous)
      first, again = File.read(File.join(FOLDER, "#{name}.md"), encoding: "UTF-8").split(AGAIN)
      previous ? "#{first}#{again}" : first
    end

    private

    def sections(body, schema, *rest) = [body, "#{OUTPUT_RULE}\n## 出力の形\n\n#{JSON.generate(schema)}\n", *rest].join("\n\n")

    def bullets(texts) = texts.map { "- #{it}" }.join("\n")
  end
end
