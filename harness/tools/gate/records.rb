class Gate
  class Records
    def self.plan_key(text)
      plan = Plan.read(text)
      Digest::SHA256.hexdigest([plan.title, plan.purpose, plan.spec].to_json)
    end

    def initialize(file)
      @file = file
    end

    def add(outcome:, commit:, plan:, files:, attempts:, plan_file: nil, base: nil, branch: nil, worktree: nil)
      FileUtils.mkdir_p(File.dirname(@file))
      entry = { "time" => Time.now.iso8601, "outcome" => outcome, "commit" => commit, "plan" => plan, "plan_file" => plan_file, "base" => base, "branch" => branch, "worktree" => worktree, "files" => files, "attempts" => attempts }
      File.open(@file, "a") { it.write("#{JSON.generate(entry)}\n") }
    rescue SystemCallError, IOError => e
      warn "could not write the record: #{e.message}"
    end

    def previous_round(file:, base:, attempts:)
      (attempts.reverse + all.reverse.select { it["plan_file"] == file && it["base"] == base }.flat_map { attempts_of(it).reverse }).find { previous?(it) }
    end

    def failures(plan_text)
      key = self.class.plan_key(plan_text)
      all.select { self.class.plan_key(it["plan"]) == key }.sum { |record| record.fetch("attempts", []).count { it["failed"] } }
    end

    def rows = all.empty? ? ["no records"] : all.reverse.map { row(it) }

    def screens(commit)
      found = all.reverse.find { it["commit"]&.start_with?(commit) }
      raise Failed, "no record: #{commit}" unless found
      attempts_of(found).map { it["screen"] }.join
    end

    private

    def all = File.file?(@file) ? File.readlines(@file, chomp: true, encoding: "UTF-8").reject(&:empty?).map { JSON.parse(it) } : []

    def row(record)
      mark = record["outcome"] == "ok" ? "✓ PASSED" : "✗ ABORTED"
      place = record["branch"].to_s.empty? ? record["worktree"] : record["branch"]
      "#{record['commit'].to_s[0, 7].ljust(7, '-')}  #{Plan.read(record['plan']).title}  #{mark} · attempt #{attempts_of(record).size}#{" · #{place}" if place}"
    end

    # 理由: attempts を持たない前の形の記録は、screens の1枚ずつを1回として読み、不合格の数は0にする
    def attempts_of(record) = record["attempts"] || record.fetch("screens", []).map { { "screen" => it, "failed" => false } }

    def previous?(attempt) = attempt["tree"].is_a?(String) && attempt["findings"].is_a?(Array) && attempt["decisions"].is_a?(Array)
  end
end
