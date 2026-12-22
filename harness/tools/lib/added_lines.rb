module AddedLines
  Line = Data.define(:file, :number, :text)

  def self.in(diff)
    file = nil
    number = 0
    diff.lines(chomp: true).filter_map do |line|
      case line
      when %r{\A\+\+\+ b/(.*)} then (file = Regexp.last_match(1)) && nil
      when /\A@@ -\S+ \+(\d+)/ then (number = Regexp.last_match(1).to_i - 1) && nil
      when /\A\+/ then Line.new(file, number += 1, line[1..])
      end
    end
  end
end
