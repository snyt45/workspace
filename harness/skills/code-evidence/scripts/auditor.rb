require_relative "fact"
require_relative "repo"

module Evidence
  class Auditor
    VERDICTS = ["", "支持", "一部", "不支持", "資料のみ"]
    CONFIRMED = ["支持", "資料のみ"]

    def initialize(repos, facts, strict)
      @repos = repos
      @facts = facts
      @strict = strict
    end

    def call
      missing = @repos.values.reject(&:commit_exists?)
      return missing.map { "repos.#{it.name}: コミット #{it.commit} が無い" } unless missing.empty?

      @facts.flat_map do |fact|
        verdict_problems(fact) +
          fact["evidence"].to_a.flat_map { evidence_problems(fact["id"], it) } +
          fact["searches"].to_a.flat_map { search_problems(fact["id"], it) }
      end
    end

    private

    def verdict_problems(fact)
      id = fact["id"]
      verdict = fact.verdict
      ng = []
      ng << "#{id}: verdict「#{verdict}」は 空 / 支持 / 一部 / 不支持 / 資料のみ のどれか" unless VERDICTS.include?(verdict)
      ng << "#{id}: コードの根拠があるのに verdict が 資料のみ" if verdict == "資料のみ" && fact.code_grounded?
      ng << "#{id}: #{fact.why_unconfirmed}（新しい確認の AI に読ませて --record する）" if @strict && !CONFIRMED.include?(fact.status)
      ng
    end

    def evidence_problems(id, evidence)
      where = "#{evidence['repo']}:#{evidence['path']}:#{evidence['lines']}"
      ng = []
      ng << "#{id}: #{where} に label が無い" if evidence["label"].to_s.empty?
      lines = @repos[evidence["repo"]]&.file_lines(evidence["path"])
      return ng << "#{id}: ファイルが無い #{where}" if lines.nil?

      first, last = line_range(evidence["lines"].to_s)
      return ng << "#{id}: 行が範囲外 #{where}（#{lines.size} 行）" unless 1 <= first && first <= last && last <= lines.size

      body = without_spaces(lines[(first - 1)..(last - 1)].join)
      evidence["snippet"].to_a.each do |snippet|
        ng << "#{id}: 抜き出し「#{snippet}」が #{where} に無い" unless body.include?(without_spaces(snippet))
      end
      ng
    end

    def search_problems(id, search)
      hits = search["repos"].flat_map { @repos.fetch(it).grep(search["pattern"], search["pathspec"].to_a) }
      ng = []
      ng << "#{id}: 検索「#{search['what']}」は count #{search['count']} と書いたが、いまは #{hits.size} 件" if hits.size != search["count"]
      search["notes"].to_h.each_key do |key|
        ng << "#{id}: 検索「#{search['what']}」の notes の #{key} がヒットに無い" unless hits.include?(key)
      end
      ng
    rescue Repo::GrepFailed => e
      ["#{id}: 検索「#{search['what']}」 #{e.message}"]
    end

    def line_range(spec)
      first, last = spec.split("-", 2)
      [Integer(first), Integer(last.to_s.empty? ? first : last)]
    end

    def without_spaces(text) = text.gsub(/[[:space:]]+/, "")
  end
end
