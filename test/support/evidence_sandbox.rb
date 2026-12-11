require "json"
require_relative "sandbox"

class EvidenceSandbox < Sandbox
  EVIDENCE = File.join(DOTFILES, "claude/.claude/skills/code-evidence/scripts/evidence.rb")
  CODE = "class Coupon\n  def expired?\n    expires_at < Time.current\n  end\nend\n".freeze

  attr_reader :commit

  def initialize
    super
    repository = git_repository("api")
    write("api/coupon.rb", CODE)
    git(repository, "add", ".")
    git(repository, "commit", "-q", "-m", "first")
    @commit = git(repository, "rev-parse", "HEAD")
  end

  def evidence_of_expired(lines: "2-4", snippet: ["expires_at < Time.current"])
    { "label" => "クーポン: 期限切れを判定する", "repo" => "api", "path" => "coupon.rb", "lines" => lines, "snippet" => snippet }
  end

  def search_for(pattern, count:, notes: {})
    { "what" => pattern, "repos" => ["api"], "pattern" => pattern, "count" => count, "notes" => notes }
  end

  def fact(id, claim, **parts)
    { "id" => id, "claim" => claim, "method" => "coupon.rb を読む", "scope" => ["api"] }.merge(parts.map { |key, value| [key.to_s, value] }.to_h)
  end

  def write_evidence(*facts, commit: @commit)
    write("evidence.json", JSON.pretty_generate("title" => "t", "repos" => { "api" => { "path" => path("api"), "commit" => commit } }, "facts" => facts))
  end

  def check(*options)
    run_ruby(EVIDENCE, "evidence.json", *options)
  end

  def record(results)
    write("result.json", results.to_json)
    check("--record", "result.json")
  end

  def fact_in_file(id)
    JSON.parse(read("evidence.json"))["facts"].find { |fact| fact["id"] == id }
  end

  def change_claim(id, claim)
    facts = JSON.parse(read("evidence.json"))["facts"]
    facts.find { |fact| fact["id"] == id }["claim"] = claim
    write_evidence(*facts)
  end
end
