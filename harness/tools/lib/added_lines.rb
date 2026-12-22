module AddedLines
  Line = Data.define(:file, :number, :text)

  def self.in(diff)
    file = number = nil
    in_header = true
    diff.each_line(chomp: true).filter_map do |row|
      if row.start_with?("diff --git ") then (in_header = true) && nil
      elsif in_header && row.start_with?("+++ ") then (file = row.delete_prefix("+++ ").delete_prefix("b/").delete_suffix("\t")) && nil
      elsif (start = row[/\A@@ -\S+ \+(\d+)/, 1]) then (in_header = false) || (number = start.to_i - 1) && nil
      elsif in_header || !row.start_with?("+") then nil
      else
        number += 1
        Line.new(file, number, row[1..])
      end
    end
  end
end
