require "json"
require_relative "checker"
require_relative "failure"
require_relative "recorder"

module Evidence
  class Cli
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

    USAGE_LINE = "usage: evidence.rb FILE [--strict] [--record RESULT]"

    def initialize(args)
      @args = args.dup
    end

    def call
      return show_usage if @args == ["-h"] || @args == ["--help"]
      file, strict, result_file = parse_arguments
      Recorder.new(file, result_file).call if result_file
      Checker.new(file, strict:).call
    rescue Failure, SystemCallError, JSON::ParserError => e
      warn "evidence.rb: #{e.message}"
      1
    end

    private

    def show_usage
      puts USAGE
      0
    end

    def parse_arguments
      strict = !@args.delete("--strict").nil?
      at = @args.index("--record")
      result_file = at && @args.slice!(at, 2)[1]
      raise Failure, USAGE_LINE if @args.size != 1 || (at && result_file.nil?)
      [@args.first, strict, result_file]
    end
  end
end
