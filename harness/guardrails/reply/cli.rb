require "json"
require_relative "answer"
require_relative "evidence"
require_relative "nihongo_rules"

module Reply
  class Cli
    USAGE = <<~TEXT
      hook - guardrails/reply の Claude Code Stop hook。返答の中の「確かめた」に付いた根拠を、この会話の記録と照合する。判断はしない。
      あわせて、日本語の返事に、nihongo の決まりから外れた書き方があれば、nihongo スキルを呼んで書き直させる。自然かどうかは判定しない。

        根拠の形    `コマンド` → `出力の一部`
        合格の条件  この会話に、そのコマンドを含む Bash の実行があり、
                    その出力に「出力の一部」がそのまま入っている（空白の違いは無視）
        対象        確かめました・確認しました・確認済み・確かめた・確認した がある行だけ。
                    「」の中、「確かめたこと」のような名詞の形、コードブロックの中は見ない
        結果        全部通れば「【guardrails/reply】check n/n (12ms) ✓」を画面に1行。通らない行があれば、
                    その行と理由を返して書き直させる（続けて2回目は止めない）

        書き方      決まり文句と申し出（「結論から言うと」「参考になれば」「必要なら調整します」など）
                    短い返事（300字以下、箇条書きなし）の太字
                    外せる読点がある文が5つ以上（trim_commas.py の判定）
        対象        日本語の返事だけ。コードの囲み・引用・表の中、インラインコード、「」の中は見ない
        結果        外れた書き方があれば、外れた行と決まりを返して書き直させる（続けて2回目は止めない）。
                    根拠と書き方の両方が外れた時は、1回の差し戻しに両方を並べる
    TEXT

    JAPANESE = /\p{Hiragana}/

    def initialize(args, input:)
      @args = args
      @input = input
    end

    def call
      return show_usage if usage_asked?

      verdicts, elapsed_ms = timed { Evidence.new(reply, hook.fetch(:transcript_path)).call }
      answer = Answer.new(verdicts:, flags:, elapsed_ms:, stop_hook_active: hook[:stop_hook_active]).call
      puts JSON.generate(answer) if answer
      0
    rescue => e
      warn "reply/hook: #{e.message}"
      1
    end

    private

    def usage_asked? = ["-h", "--help"].include?(@args.first)

    def show_usage
      puts(USAGE)
      0
    end

    def flags = reply.match?(JAPANESE) ? NihongoRules.new(reply).flags : []

    def reply = hook[:last_assistant_message] || ""

    def hook = @hook ||= JSON.parse(@input.read, symbolize_names: true)

    def timed
      started = now_ms
      result = yield
      [result, now_ms - started]
    end

    def now_ms = Process.clock_gettime(Process::CLOCK_MONOTONIC, :float_millisecond)
  end
end
