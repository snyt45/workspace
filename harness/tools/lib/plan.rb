require "yaml"

# 例: plan = Plan.read(File.read("docs/plans/名前.yml"))
# 例: plan.title   => "名前が空の時に、登録を断る"
# 例: plan.scope   => ["app/models/user.rb", "spec/models/*.rb"]（範囲の glob の一覧）
# 例: plan.spec    => ["名前が空のユーザーを登録すると、…"]（仕様の一覧）
# 例: plan.missing => 無いキーと、形の違うキーの全部の名前（YAML として読めない時は yaml）
# 例: plan.valid?  => missing が空
module Plan
  TEXT_KEYS = %w[title purpose]
  LIST_KEYS = %w[scope spec design]
  Result = Struct.new(:title, :purpose, :scope, :spec, :design, :missing, keyword_init: true) do
    def valid? = missing.empty?
  end

  module_function

  def read(text)
    data = YAML.safe_load(text)
    return result({}, ["yaml"]) unless data.is_a?(Hash)

    missing = TEXT_KEYS.reject { text?(data[it]) } + LIST_KEYS.reject { list?(data[it]) }
    result(data, %w[title purpose scope spec design] & missing)
  rescue Psych::Exception
    result({}, ["yaml"])
  end

  def result(data, missing)
    Result.new(title: data["title"].to_s.strip, purpose: data["purpose"].to_s.strip, scope: data["scope"], spec: data["spec"], design: data["design"], missing: missing)
  end

  def text?(value) = value.is_a?(String) && !value.strip.empty?
  def list?(value) = value.is_a?(Array) && !value.empty? && value.all? { text?(it) }
end
