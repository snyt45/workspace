require_relative "skip"

module Progress
  class PlanList
    def initialize(repo, path)
      @repo = repo
      @path = path
    end

    def groups
      lines = File.read(File.join(@repo, @path), encoding: "UTF-8").split("\n")
      start = lines.index { |l| l.strip.match?(/\A##\s+順番\s*\z/) }
      raise "no 順番 section in #{@path}" unless start
      groups = []
      cur = nil
      lines.each_with_index.drop(start + 1).each do |raw, index|
        break if raw.match?(/\A##\s+\S/)
        line = raw.strip
        next if line.empty?
        if (m = line.match(/\A###\s+(\S+?)\.\s+(.+)\z/))
          cur = { "id" => m[1], "title" => m[2].strip, "why" => "", "items" => [] }
          groups << cur
        elsif cur && cur["why"].empty? && (m = line.match(/\Aなぜ[:：]\s*(.*)\z/))
          cur["why"] = m[1].strip
        elsif cur && (m = line.match(/\A- \[([ xX])\]\s+(\S+)\s+(.*)\z/))
          cur["items"] << { "id" => m[2], "done" => m[1] != " ", "title" => m[3].split(" — ", 2).first.to_s.strip }
        else
          Progress.skip("#{@path}:#{index + 1}", "unreadable line: #{line}")
        end
      end
      raise "no groups in #{@path}" if groups.empty?
      groups
    end
  end
end
