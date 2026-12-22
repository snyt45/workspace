require "json"
require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"
require_relative "scripts/cli"

class EvidenceWorld < Sandbox
  SCRIPT = File.join(Sandbox::DOTFILES, "harness/skills/code-evidence/scripts/evidence.rb")
  CODE = "class Coupon\n  def expired?\n    expires_at < Time.current\n  end\nend\n"

  attr_reader :commit

  def initialize
    super
    repository = git_repository("api")
    write("api/coupon.rb", CODE)
    write("api/other.rb", "expires_at\n")
    git(repository, "add", ".")
    git(repository, "commit", "-q", "-m", "first")
    @commit = git(repository, "rev-parse", "HEAD")
  end

  def evidence(lines: "2-4", snippet: ["expires_at < Time.current"], label: "判定", path: "coupon.rb")
    { "label" => label, "repo" => "api", "path" => path, "lines" => lines, "snippet" => snippet }
  end

  def search(pattern: "expires_at", count: 1, notes: {})
    { "what" => pattern, "repos" => ["api"], "pattern" => pattern, "pathspec" => ["coupon.rb"], "count" => count, "notes" => notes }
  end

  def fact(id, claim = "期限を判定する", **parts)
    { "id" => id, "claim" => claim, "method" => "coupon.rb を読む", "scope" => ["api"] }.merge(parts.transform_keys(&:to_s))
  end

  def write_facts(*facts, commit: @commit)
    repos = { "api" => { "path" => path("api"), "commit" => commit } }
    write("evidence.json", JSON.pretty_generate("title" => "t", "repos" => repos, "facts" => facts))
  end

  def evidence_rb(*args) = run_ruby(SCRIPT, *args)

  def check(*options) = evidence_rb("evidence.json", *options)

  def record(results)
    write("result.json", results.to_json)
    check("--record", "result.json")
  end

  def saved_facts = JSON.parse(read("evidence.json"))["facts"]

  def rewrite_claim(claim) = write_facts(saved_facts.first.merge("claim" => claim))
end

RSpec.part do
  let(:world) { EvidenceWorld.new }
  after { world.cleanup }

  def ng_lines(result) = result.stdout.lines(chomp: true).grep(/\A- (F\d+|repos\.\w+): /)
  def ng_ids(result) = ng_lines(result).map { it[/\A- ([\w.]+):/, 1] }
  def listed_ids(result) = result.stdout.scan(/^- (F\d+) /).flatten
  def totals(result) = %i[facts ng to_confirm unverified].zip(result.stdout.lines.last.scan(/\d+/).map(&:to_i)).to_h

  requirement "code-evidence は、指定コミットのコードを pathspec の範囲で読み、空白の違いを無視して照合する" do
    it "照合が通る" do
      world.write_facts(world.fact("F1", evidence: [world.evidence(lines: "3", snippet: ["expires_at<Time.current"])], searches: [world.search]))
      world.write("api/coupon.rb", "消した\n")

      result = world.check

      expect([result.exit_code, totals(result)]).to eq [0, { facts: 1, ng: 0, to_confirm: 1, unverified: 0 }]
    end
  end

  requirement "code-evidence は、コードと合わない根拠と検索を、事実ごとに NG にして 1 で終わる" do
    it "NG にする" do
      wrong = {
        "created_at" => { evidence: [world.evidence(snippet: ["created_at"])] },
        "coupon.rb:9" => { evidence: [world.evidence(lines: "9")] },
        "missing.rb" => { evidence: [world.evidence(path: "missing.rb")] },
        "coupon.rb:2-4" => { evidence: [world.evidence(label: "")] },
        "expires_at" => { searches: [world.search(count: 2)] },
        "coupon.rb:8" => { searches: [world.search(notes: { "api:coupon.rb:3" => "判定", "api:coupon.rb:8" => "古い" })] },
        "(unclosed" => { searches: [world.search(pattern: "(unclosed", count: 0)] },
      }
      world.write_facts(*wrong.values.each_with_index.map { |parts, n| world.fact("F#{n + 1}", **parts) })

      result = world.check

      expect(result.exit_code).to eq 1
      expect(ng_ids(result)).to eq (1..wrong.size).map { "F#{it}" }
      ng_lines(result).zip(wrong.keys).each { |line, piece| expect(line).to include(piece) }
      expect(result.stdout).not_to include("coupon.rb:3")
    end
  end

  requirement "code-evidence は、リポジトリに指定コミットが無ければ、コミットが無いことだけを NG にする" do
    it "NG にする" do
      world.write_facts(world.fact("F1", evidence: [world.evidence]), commit: "0" * 40)

      result = world.check

      expect([result.exit_code, ng_ids(result)]).to eq [1, ["repos.api"]]
      expect(ng_lines(result).first).to include("0" * 40)
    end
  end

  requirement "code-evidence は、コードも資料も根拠に無い事実を、NG でなく未確認として数える" do
    it "数える" do
      world.write_facts(world.fact("F1"), world.fact("F2", sources: [{ "label" => "資料" }]))

      result = world.check

      expect([result.exit_code, totals(result)]).to eq [0, { facts: 2, ng: 0, to_confirm: 1, unverified: 1 }]
    end
  end

  requirement "code-evidence は、無いと主張して検索の無い事実を、NG にせず注意に出す" do
    it "注意に出す" do
      grounds = { evidence: [world.evidence] }
      world.write_facts(world.fact("F1", "期限は今としか比べない", **grounds),
                        world.fact("F2", "期限がないと失敗する", **grounds),
                        world.fact("F3", "期限は今としか比べない", searches: [world.search]))
      world.record(%w[F1 F2 F3].to_h { [it, { "verdict" => "支持" }] })

      result = world.check

      expect([result.exit_code, listed_ids(result)]).to eq [0, ["F1"]]
    end
  end

  requirement "code-evidence は、決まった値でない verdict と、コードの根拠がある事実の資料のみを NG にする" do
    it "NG にする" do
      world.write_facts(world.fact("F1", evidence: [world.evidence], verdict: "OK"),
                        world.fact("F2", evidence: [world.evidence], verdict: "資料のみ"))

      expect(ng_ids(world.check)).to eq %w[F1 F2]
    end
  end

  requirement "code-evidence は、--record で確認を書き込み、--strict では支持と資料のみだけを通す" do
    it "通す" do
      grounds = { evidence: [world.evidence] }
      world.write_facts(world.fact("F1", **grounds), world.fact("F2", sources: [{ "label" => "資料" }]), world.fact("F3", **grounds))

      world.record("F1" => { "verdict" => "支持", "reason" => "行がある" }, "F2" => { "verdict" => "資料のみ" },
                   "F3" => { "verdict" => "不支持" })
      result = world.check("--strict")

      expect(world.saved_facts.first.values_at("verdict", "verdict_reason")).to eq ["支持", "行がある"]
      expect([result.exit_code, ng_ids(result)]).to eq [1, ["F3"]]
    end
  end

  requirement "code-evidence は、確認の後に中身が変わった事実を、確認がまだの事実に戻す" do
    it "戻す" do
      world.write_facts(world.fact("F1", evidence: [world.evidence]))
      world.record("F1" => { "verdict" => "支持" })

      world.rewrite_claim("期限を明日と比べる")
      result = world.check("--strict")

      expect([result.exit_code, ng_ids(result), totals(result)]).to eq [1, ["F1"], { facts: 1, ng: 1, to_confirm: 1, unverified: 0 }]
    end
  end

  requirement "code-evidence は、知らない事実の入った確認を、何も書き込まずに失敗にする" do
    it "失敗にする" do
      world.write_facts(world.fact("F1", evidence: [world.evidence]))
      before = world.read("evidence.json")

      result = world.record("F1" => { "verdict" => "支持" }, "F9" => { "verdict" => "支持" })

      expect([result.exit_code, world.read("evidence.json")]).to eq [1, before]
      expect(result.stderr).to include("F9")
    end
  end

  requirement "code-evidence は、--help で使い方を出し、引数が足りなければ失敗にする" do
    it "使い方を出す" do
      world.write_facts(world.fact("F1"))

      help = world.evidence_rb("--help")
      missing = world.check("--record")

      expect([help.exit_code, help.stdout]).to eq [0, Evidence::Cli::USAGE]
      expect([missing.exit_code, missing.stderr.include?(Evidence::Cli::USAGE_LINE)]).to eq [1, true]
    end
  end
end
