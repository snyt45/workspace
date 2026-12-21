module Reply
  class Answer
    HOOK_LABEL = "【guardrails/reply】"
    EVIDENCE_REQUEST = "実行したコマンドと、その出力の一部を `コマンド` → `出力の一部` の形で同じ行に付けるか、確かめていないと書き直す。"
    NIHONGO_REQUEST = "nihongo スキルを呼んでから、決まりから外れた行を直して書き直す。"
    REWRITE_NOTE = "直した返事は、最初に「（guardrails/reply の指摘で直す）」と1行書いてから。"

    Problem = Data.define(:headline, :details, :request, :summary)

    def initialize(verdicts:, flags:, elapsed_ms:, stop_hook_active:)
      @verdicts = verdicts
      @flags = flags
      @elapsed_ms = elapsed_ms
      @stop_hook_active = stop_hook_active
    end

    def call
      return passed if failed.empty? && @flags.empty?

      rejected
    end

    private

    def failed = @failed ||= @verdicts.reject(&:ok?)

    def passed
      return nil if @verdicts.empty?

      { "systemMessage" => format("%scheck %d/%d (%.0fms) ✓", HOOK_LABEL, @verdicts.size, @verdicts.size, @elapsed_ms) }
    end

    def rejected
      problems = [evidence_problem, nihongo_problem].compact
      summary = "#{HOOK_LABEL}#{problems.map(&:summary).join('、')}"
      details = [problems.first.details, *problems.drop(1).flat_map { [it.headline, it.details] }].join("\n")
      request = [*problems.map(&:request), REWRITE_NOTE].join("\n")
      return { "systemMessage" => "#{summary}\n#{details}" } if @stop_hook_active

      # 理由: Claude Code は block の reason を画面にも出すので、systemMessage は1行だけにする
      { "systemMessage" => summary, "decision" => "block", "reason" => "#{HOOK_LABEL}#{problems.first.headline}\n#{details}\n#{request}" }
    end

    def evidence_problem
      return if failed.empty?

      Problem.new("No evidence for lines that say you checked:", failed.map { "- #{it.result}: #{it.line}" }.join("\n"), EVIDENCE_REQUEST,
                  format("check %d/%d (%.0fms) ✗", @verdicts.size - failed.size, @verdicts.size, @elapsed_ms))
    end

    def nihongo_problem
      return if @flags.empty?

      Problem.new("The reply breaks nihongo rules:", flag_details, NIHONGO_REQUEST, format("決まりから外れた書き方 %d 種類 ✗", @flags.size))
    end

    def flag_details = @flags.map { |rule, lines| "- #{rule}\n#{lines.map { "    #{it}" }.join("\n")}" }.join("\n")
  end
end
