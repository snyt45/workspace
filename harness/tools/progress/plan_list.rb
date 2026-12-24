require_relative "../lib/plan_list_format"
require_relative "skip"

module Progress
  class PlanList
    def initialize(repo, path)
      @repo = repo
      @path = path
    end

    def groups
      lines = File.read(File.join(@repo, @path), encoding: "UTF-8").split("\n")
      section = PlanListFormat.section(lines)
      raise "no 順番 section in #{@path}" unless section
      groups = []
      cur = nil
      section.each do |raw, index|
        line = raw.strip
        next if line.empty?
        if (m = line.match(/\A###\s+(\S+?)\.\s+(.+)\z/))
          cur = { "id" => m[1], "title" => m[2].strip, "why" => "", "items" => [] }
          groups << cur
        elsif cur && cur["why"].empty? && (m = line.match(/\Aなぜ[:：]\s*(.*)\z/))
          cur["why"] = m[1].strip
        elsif cur && (item = PlanListFormat.item(line))
          cur["items"] << { "id" => item.number, "done" => item.done, "title" => item.text.split(" — ", 2).first.to_s.strip }
        else
          Progress.skip("#{@path}:#{index + 1}", "unreadable line: #{line}")
        end
      end
      raise "no groups in #{@path}" if groups.empty?
      groups
    end
  end
end
