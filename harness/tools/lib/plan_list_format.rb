module PlanListFormat
  SECTION = /\A##\s+順番\s*\z/
  NEXT_SECTION = /\A##\s+\S/
  ITEM = /\A- \[([ xX])\]\s+(\S+)\s+(.*)\z/

  Item = Data.define(:number, :done, :text)

  def self.item(line) = line.strip.match(ITEM)&.then { Item.new(number: it[2], done: it[1] != " ", text: it[3]) }

  def self.tick(line, commit) = line.sub("- [ ]", "- [x]").sub(/\s*\z/) { "（#{commit}）#{it}" }

  def self.number_in(file) = File.basename(file.to_s).sub(/\.ya?ml\z/i, "")[/\A[A-Za-z0-9]+-[A-Za-z0-9]+/]

  def self.section(lines)
    start = lines.index { it.strip.match?(SECTION) }
    start && lines.each_with_index.drop(start + 1).take_while { |line, _| !line.match?(NEXT_SECTION) }
  end
end
