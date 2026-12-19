module Criteria
  module_function

  JUDGE_SECTION = "合格の決め方"

  # 例: [["価値がある", ["目的を満たしている"]], ["変更しやすい", ["責務が分かれている", "同じ知識が2か所に無い"]]]
  def items(text)
    text.split(/^(?=## )/).filter_map do |section|
      title, *body = section.lines
      next unless title.start_with?("## ")
      name = title.delete_prefix("## ").strip
      names = body.grep(/\A- /).map { it.delete_prefix("- ").strip }
      [name, names] unless name == JUDGE_SECTION || names.empty?
    end
  end
end
