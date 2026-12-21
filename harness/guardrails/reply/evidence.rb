require_relative "text"
require_relative "transcript"

module Reply
  class Evidence
    Verdict = Data.define(:result, :line) do
      def ok? = result == OK
    end

    OK = "ok"
    NO_EVIDENCE = "根拠なし"
    MISMATCH = "照合できない"
    SPACE = Text::SPACE
    # 例: 確かめた。→ 当たる、確かめたこと → 当たらない
    CLAIM = /確かめました|確認しました|確認済み|(?:確かめた|確認した)(?=[。、）)]|#{SPACE}|\z|ところ)/
    EVIDENCE = /`([^`]+)`#{SPACE}*→#{SPACE}*`([^`]+)`/

    def initialize(reply, transcript_path)
      @reply = reply
      @transcript = Transcript.new(transcript_path)
    end

    # 例: [Verdict("照合できない", "確かめました（`mise run test` → `ok wt 9/9`）。")]
    def call
      runs = @transcript.bash_runs
      Text.new(@reply).lines_outside_code.filter_map do |line|
        Verdict.new(judge(line, runs), Text.trim(line)) if claim?(line)
      end
    end

    private

    def claim?(line) = CLAIM.match?(line.gsub(Text::QUOTE, ""))

    def judge(line, runs)
      evidence = line.scan(EVIDENCE)
      return NO_EVIDENCE if evidence.empty?

      shown?(evidence, runs) ? OK : MISMATCH
    end

    def shown?(evidence, runs)
      evidence.all? do |command, output_part|
        runs.any? { |run_command, output| run_command.include?(command) && output.include?(Text.without_spaces(output_part)) }
      end
    end
  end
end
