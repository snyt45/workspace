module Talk
  module Label
    HALF_WIDTH = /[\x00-\x7F｡-ﾟ]/

    def self.plain(text) = text.to_s.delete("`").strip
    def self.width(text) = text.each_char.sum { it.match?(HALF_WIDTH) ? 0.5 : 1 }
  end
end
