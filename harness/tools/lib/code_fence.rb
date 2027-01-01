module CodeFence
  MARK = /\A {0,3}(`{3,}(?=[^`]*\z)|~{3,})/

  def self.outside(lines)
    fence = nil
    lines.map do |text|
      mark = text[MARK, 1]
      if fence
        fence = nil if mark&.start_with?(fence) && text.strip == mark
        false
      elsif mark
        fence = mark
        false
      else
        true
      end
    end
  end
end
