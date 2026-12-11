#!/opt/homebrew/opt/ruby/bin/ruby
require "digest"
require "json"
require "open3"

USAGE = <<~TEXT
  evidence.rb - code-evidence の evidence.json を照合する。判断はしない。コードは各リポジトリの指定コミットから git で読むので、何度動かしても同じ結果になる。

  使い方:
    evidence.rb FILE                    照合して結果を出す。NG があれば exit 1
    evidence.rb FILE --strict           確認が済んでいない事実（資料のみ を除く）も NG にする。ページを作る前に使う
    evidence.rb FILE --record RESULT    確認の AI が返した {"F1": {"verdict": "支持", "reason": "..."}, ...} を書き込む
                                        書き込むときに、その事実の中身のハッシュも記録する

  evidence.json の形:
    {
      "title": "...",
      "repos": {"api": {"path": "~/work/api", "commit": "063537a22dcb"}, ...},
      "facts": [{
        "id": "F1", "claim": "主張", "method": "調べ方（起点 → 探し方 → どこまで）", "scope": ["api", ...],
        "evidence": [{"label": "何のコードか: 何をしているか", "repo": "api", "path": "config/routes.rb",
                      "lines": "144-145", "snippet": ["要の行", ...]}],
        "searches": [{"what": "潰すもの", "repos": [...], "pattern": "PCRE", "pathspec": ["app/models"], "count": 11,
                      "notes": {"api:app/controllers/x.rb:70": "関係ないヒットの理由"}}],
        "sources": [{"label": "資料の名前", "url": "..."},
                    {"label": "DB で確かめたこと", "query": "select ...", "result": "結果", "at": "2026-10-22 10:00 JST", "env": "sandbox"}],
        "verdict": "" | "支持" | "一部" | "不支持" | "資料のみ",
        "verdict_reason": "確認した AI の結論を1文",
        "verified_hash": "確認したときの中身のハッシュ（--record が書く）"
      }]
    }
    pathspec は任意。git grep の -- の後ろに渡す（リポジトリの中のパスで絞る）
    notes は任意。関係ないヒットに理由を付ける。キーは repo:path:line で、いまのヒットに無いキーは NG

  確認の状態（status）:
    verdict があり、verified_hash がいまの中身と一致するときだけ verdict を有効とみなす
    一致しなければ「確認の後に中身が変わった」として、確認は まだ（""）に戻る
    資料のみ は evidence と searches が無い事実にだけ付けられる

  検査:
    - repos の各コミットが存在すること
    - evidence: label があること。そのコミットにファイルと行があり、snippet の各要素が行の範囲にあること（空白の違いは無視）
    - searches: 各リポジトリのコミットで git grep -P し、ヒットの行数が count と一致すること。notes のキーがヒットにあること
    - 根拠（evidence / searches / sources）が1つも無い事実は 未確認 として数える
    - verdict が決まった値であること
    - --strict のときは、status が 支持 / 資料のみ でない事実を NG にする
  無いことの主張（claim に だけ / しか / 無い / しない / できない / 見ない、文末や句読点の直前の ない）で searches が無いものは、注意として出す（NG にはしない）
TEXT

VERDICTS = ["", "支持", "一部", "不支持", "資料のみ"].freeze
CONFIRMED = ["支持", "資料のみ"].freeze

def main(argv)
  return puts(USAGE) if argv == ["-h"] || argv == ["--help"]

  file, strict, result_file = parse(argv)
  cmd_record(file, result_file) if result_file
  cmd_check(file, strict)
end

def parse(argv)
  args = argv.dup
  strict = !args.delete("--strict").nil?
  at = args.index("--record")
  result_file = at && args.slice!(at, 2)[1]
  usage_error if args.size != 1 || (at && result_file.nil?)
  [args.first, strict, result_file]
end

def usage_error
  abort "evidence.rb: usage: evidence.rb FILE [--strict] [--record RESULT]"
end

def cmd_record(file, result_file)
  raw = read_json(file)
  facts = raw["facts"].map { |fact| [fact["id"], Fact.new(fact)] }.to_h
  results = read_json(result_file)
  results.each do |id, result|
    abort "evidence.rb: #{id} is not in #{file}" unless facts.key?(id)
    facts[id].record(result["verdict"], result.fetch("reason", ""))
  end
  File.write(file, JSON.pretty_generate(raw) + "\n")
  puts "#{results.size} 件の確認を書き込んだ"
end

def cmd_check(file, strict)
  data = read_json(file)
  repos = data["repos"].map { |name, repo| [name, Repo.new(name, repo["path"], repo["commit"])] }.to_h
  facts = data["facts"].map { |fact| Fact.new(fact) }
  ng = problems(repos, facts, strict)
  unverified = facts.reject(&:grounded?)
  todo = facts.select { |fact| fact.grounded? && !CONFIRMED.include?(fact.status) }
  read_only = facts.select { |fact| fact.grounded? && fact.absence? && fact["searches"].to_a.empty? }
  report(
    "NG" => ng,
    "確認が要る（新しい確認の AI に読ませる）" => todo.map { |fact| "#{fact['id']} [#{fact.status_label}] #{fact['claim']}" },
    "無いことの主張で、検索が無い（読んだ範囲で確認）" => read_only.map { |fact| "#{fact['id']} #{fact['claim']}" },
    "未確認" => unverified.map { |fact| "#{fact['id']} #{fact['claim']}" },
  )
  puts "\n事実 #{facts.size} / NG #{ng.size} / 確認が要る #{todo.size} / 未確認 #{unverified.size}"
  exit(ng.empty? ? 0 : 1)
end

def problems(repos, facts, strict)
  missing = repos.values.reject(&:commit_exists?)
  return missing.map { |repo| "repos.#{repo.name}: コミット #{repo.commit} が無い" } unless missing.empty?

  facts.flat_map do |fact|
    verdict_problems(fact, strict) +
      fact["evidence"].to_a.flat_map { |evidence| evidence_problems(fact["id"], evidence, repos) } +
      fact["searches"].to_a.flat_map { |search| search_problems(fact["id"], search, repos) }
  end
end

def verdict_problems(fact, strict)
  id = fact["id"]
  verdict = fact.verdict
  ng = []
  ng << "#{id}: verdict「#{verdict}」は 空 / 支持 / 一部 / 不支持 / 資料のみ のどれか" unless VERDICTS.include?(verdict)
  ng << "#{id}: コードの根拠があるのに verdict が 資料のみ" if verdict == "資料のみ" && fact.code_grounded?
  ng << "#{id}: #{fact.why_unconfirmed}（新しい確認の AI に読ませて --record する）" if strict && !CONFIRMED.include?(fact.status)
  ng
end

def evidence_problems(id, evidence, repos)
  where = "#{evidence['repo']}:#{evidence['path']}:#{evidence['lines']}"
  ng = []
  ng << "#{id}: #{where} に label が無い" if evidence["label"].to_s.empty?
  repo = repos[evidence["repo"]]
  lines = repo && repo.file_lines(evidence["path"])
  return ng << "#{id}: ファイルが無い #{where}" if lines.nil?

  first, last = line_range(evidence["lines"].to_s)
  return ng << "#{id}: 行が範囲外 #{where}（#{lines.size} 行）" unless 1 <= first && first <= last && last <= lines.size

  body = without_spaces(lines[(first - 1)..(last - 1)].join)
  evidence["snippet"].to_a.each do |snippet|
    ng << "#{id}: 抜き出し「#{snippet}」が #{where} に無い" unless body.include?(without_spaces(snippet))
  end
  ng
end

def search_problems(id, search, repos)
  hits = search["repos"].flat_map { |name| repos.fetch(name).grep(search["pattern"], search["pathspec"].to_a) }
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

def without_spaces(text)
  text.gsub(/[[:space:]]+/, "")
end

def report(sections)
  sections.each do |title, items|
    next if items.empty?

    puts "## #{title}"
    puts items.map { |item| "- #{item}" }.join("\n")
  end
end

class Fact
  ABSENCE = /だけ|しか|無い|しない|できない|見ない|ない(?=\n?\z|[。、）)])/.freeze
  HASHED = %w[claim method scope evidence searches sources].freeze

  def initialize(hash)
    @hash = hash
  end

  def [](key)
    @hash[key]
  end

  def verdict
    @hash.fetch("verdict", "")
  end

  def status
    !verdict.to_s.empty? && @hash["verified_hash"] == content_hash ? verdict : ""
  end

  def stale?
    !verdict.to_s.empty? && status.empty?
  end

  def status_label
    stale? ? "確認の後に変わった" : (status.empty? ? "まだ" : status)
  end

  def why_unconfirmed
    return "確認の後に中身が変わった" if stale?

    verdict.to_s.empty? ? "確認がまだ" : "確認が #{verdict}"
  end

  def code_grounded?
    !@hash["evidence"].to_a.empty? || !@hash["searches"].to_a.empty?
  end

  def grounded?
    code_grounded? || !@hash["sources"].to_a.empty?
  end

  def absence?
    ABSENCE.match?(@hash["claim"].to_s)
  end

  def record(verdict, reason)
    @hash["verdict"] = verdict
    @hash["verdict_reason"] = reason
    @hash["verified_hash"] = content_hash
  end

  private

  def content_hash
    Digest::SHA256.hexdigest(json_as_python_sort_keys_dumps(HASHED.map { |key| [key, @hash[key]] }.to_h))[0, 16]
  end

  def json_as_python_sort_keys_dumps(value)
    case value
    when Hash then "{" + value.sort.map { |key, item| "#{key.to_json}: #{json_as_python_sort_keys_dumps(item)}" }.join(", ") + "}"
    when Array then "[" + value.map { |item| json_as_python_sort_keys_dumps(item) }.join(", ") + "]"
    else value.to_json
    end
  end
end

class Repo
  class GrepFailed < StandardError; end

  attr_reader :name, :commit

  def initialize(name, path, commit)
    @name = name
    @dir = File.expand_path(path)
    @commit = commit
  end

  def commit_exists?
    git("cat-file", "-e", "#{@commit}^{commit}")[1].success?
  end

  def file_lines(path)
    out, status = git("show", "#{@commit}:#{path}")
    status.success? ? out.lines.map(&:chomp) : nil
  end

  def grep(pattern, pathspec)
    out, status, err = git("grep", "-n", "-I", "-P", "-e", pattern, @commit, "--", *pathspec)
    raise GrepFailed, "#{@name}: #{err.strip}" unless [0, 1].include?(status.exitstatus)

    out.lines.map do |line|
      _commit, path, number, = line.chomp.split(":", 4)
      "#{@name}:#{path}:#{Integer(number)}"
    end
  end

  private

  def git(*args)
    out, err, status = Open3.capture3("git", "-C", @dir, *args)
    [out.force_encoding("UTF-8"), status, err.force_encoding("UTF-8")]
  end
end

def read_json(file)
  JSON.parse(File.read(file, encoding: "UTF-8"))
end

begin
  main(ARGV)
rescue SystemCallError, JSON::ParserError => e
  abort "evidence.rb: #{e.message}"
end
