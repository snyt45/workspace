# 理由: 計画の読み方を1か所に置き、gate と review が同じ物を使う（型の説明は skills/write-plan/SKILL.md）
# 例: plan = Plan.read(File.read("docs/plans/名前.md"))
# 例: plan.title   => "名前が空の時に、登録を断る"
# 例: plan.scope   => ["app/models/user.rb", "spec/models/*.rb"]（範囲の glob の一覧）
# 例: plan.spec    => ["名前が空のユーザーを登録すると、…"]（仕様の一覧）
# 例: plan.fields  => { "目的" => "…", "範囲" => "- …", "仕様" => "- …", "設計方針" => "- …" }（欄ごとの文）
# 例: plan.missing => 欄が無い・中身が空・範囲か仕様が箇条書きでない、の全部の欄の名前
# 例: plan.valid?  => missing が空
module Plan
  FIELDS = %w[目的 範囲 仕様 設計方針]
  LIST_FIELDS = %w[範囲 仕様]
  Result = Struct.new(:title, :fields, :scope, :spec, :missing, keyword_init: true) do
    def valid? = missing.empty?
  end

  module_function

  def read(text)
    title = text[/^# +(.+?)\s*$/, 1].to_s
    fields = sections(text)
    lists = LIST_FIELDS.to_h { [it, items(fields[it])] }
    scope = lists["範囲"]
    spec = lists["仕様"]
    missing = []
    missing << "題" if title.empty?
    FIELDS.each { |name| missing << name if fields[name].to_s.empty? || (LIST_FIELDS.include?(name) && lists[name].empty?) }
    Result.new(title: title, fields: fields.slice(*FIELDS), scope: scope, spec: spec, missing: missing)
  end

  def sections(text)
    text.split(/^## +/).drop(1).to_h do |part|
      name, *body = part.lines
      [name.strip, body.join.strip]
    end
  end

  # 理由: 地の文や字下げの入れ子が混ざった欄を、glob や仕様として誤って読まないために、全部の行が「- 」で始まる時だけ項目にする
  def items(body)
    lines = body.to_s.lines.map(&:rstrip).reject(&:empty?)
    lines.all? { it.start_with?("- ") } ? lines.map { it.delete_prefix("- ").strip } : []
  end
end
