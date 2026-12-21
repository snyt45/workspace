require "digest"
require "json"

module Evidence
  class Fact
    ABSENCE = /だけ|しか|無い|しない|できない|見ない|ない(?=\n?\z|[。、）)])/
    HASHED = %w[claim method scope evidence searches sources]

    def initialize(hash)
      @hash = hash
    end

    def [](key) = @hash[key]
    def verdict = @hash.fetch("verdict", "")
    def status = !verdict.to_s.empty? && @hash["verified_hash"] == content_hash ? verdict : ""
    def stale? = !verdict.to_s.empty? && status.empty?

    def status_label
      return "確認の後に変わった" if stale?

      status.empty? ? "まだ" : status
    end

    def why_unconfirmed
      return "確認の後に中身が変わった" if stale?

      verdict.to_s.empty? ? "確認がまだ" : "確認が #{verdict}"
    end

    def code_grounded? = !@hash["evidence"].to_a.empty? || !@hash["searches"].to_a.empty?
    def grounded? = code_grounded? || !@hash["sources"].to_a.empty?
    def absence? = ABSENCE.match?(@hash["claim"].to_s)

    def record(verdict, reason)
      @hash["verdict"] = verdict
      @hash["verdict_reason"] = reason
      @hash["verified_hash"] = content_hash
    end

    private

    def content_hash
      Digest::SHA256.hexdigest(json_as_python_sort_keys_dumps(HASHED.to_h { [it, @hash[it]] }))[0, 16]
    end

    def json_as_python_sort_keys_dumps(value)
      case value
      when Hash then "{" + value.sort.map { |key, item| "#{key.to_json}: #{json_as_python_sort_keys_dumps(item)}" }.join(", ") + "}"
      when Array then "[" + value.map { json_as_python_sort_keys_dumps(it) }.join(", ") + "]"
      else value.to_json
      end
    end
  end
end
