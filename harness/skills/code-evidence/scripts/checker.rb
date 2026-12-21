require_relative "auditor"
require_relative "fact"
require_relative "json_file"
require_relative "repo"

module Evidence
  class Checker
    def initialize(file, strict:)
      @file = file
      @strict = strict
    end

    def call
      data = JsonFile.read(@file)
      repos = data["repos"].to_h { |name, repo| [name, Repo.new(name, repo["path"], repo["commit"])] }
      facts = data["facts"].map { Fact.new(it) }
      ng = Auditor.new(repos, facts, @strict).call
      print_report(ng, facts)
      ng.empty? ? 0 : 1
    end

    private

    def print_report(ng, facts)
      unverified = facts.reject(&:grounded?)
      todo = facts.select { it.grounded? && !Auditor::CONFIRMED.include?(it.status) }
      read_only = facts.select { it.grounded? && it.absence? && it["searches"].to_a.empty? }
      report(
        "NG" => ng,
        "確認が要る（新しい確認の AI に読ませる）" => todo.map { "#{it['id']} [#{it.status_label}] #{it['claim']}" },
        "無いことの主張で、検索が無い（読んだ範囲で確認）" => read_only.map { "#{it['id']} #{it['claim']}" },
        "未確認" => unverified.map { "#{it['id']} #{it['claim']}" },
      )
      puts "\n事実 #{facts.size} / NG #{ng.size} / 確認が要る #{todo.size} / 未確認 #{unverified.size}"
    end

    def report(sections)
      sections.each do |title, items|
        next if items.empty?

        puts "## #{title}"
        puts items.map { "- #{it}" }.join("\n")
      end
    end
  end
end
