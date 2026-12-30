require_relative "evidence"
require_relative "evidence_html"
require_relative "failed"

module Talk
  class CodeParts
    Item = Data.define(:entry, :excerpt)

    def initialize
      @groups = []
    end

    def places(texts)
      raise Failed, "class が code の details にファイルの場所がありません" if texts.any? { |text| Evidence.new(text).entries.empty? }
      Evidence.check_code(texts)
      @groups = texts.map do |text|
        Evidence.new(text).entries.map { |entry| Item.new(entry:, excerpt: Evidence.excerpt(entry)) }
      end
      { "parts" => @groups.map { |group| group.map { |item| { "code" => item.excerpt.code, "language" => item.excerpt.language } } } }
    end

    def html(highlighted_groups)
      bodies = @groups.zip(highlighted_groups).map do |group, highlighted|
        shown = group.zip(highlighted).map do |item, lines|
          Evidence::Shown.new(entry: item.entry, excerpt: item.excerpt, highlighted: lines)
        end
        EvidenceHtml.new("", [EvidenceHtml::Item.new(text_html: nil, places: shown)]).list
      end
      { "html" => bodies }
    end
  end
end
