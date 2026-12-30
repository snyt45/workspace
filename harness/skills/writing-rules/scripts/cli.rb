require_relative "text_lint"
require_relative "type_lint"

module Lint
  class Cli
    USAGE = <<~TEXT
      lint.rb - writing-rules の検査。外に出す日本語の文章（Markdown）から、くり返し指摘されたことを機械で拾う。直さない
      usage: lint.rb [--type <型>] [--repo <場所>] <file.md>...   （- か、ファイル無しで標準入力）

      --type <型>     types/<型>.md の「必ず要る見出し:」が、見出しか太字の行として全部あるかも見る。agenda は「問題」に表があるかも見る
      --repo <場所>   文書の中の行内コードのパスが、その場所から開けるかも見る（glob・< > の見本・URL は除く）
      前置きと締め    「結論から言うと」「参考になれば幸いです」のような決まり文句（コードと引用の外）
      キーの記号      ⌘⌥⇧⌃ を Cmd・Option・Shift・Ctrl と名前で書いているか（コードと引用の外）
      経緯            会話や制作の経緯を指す言葉（前の案、今の実装、決定済み、〜に変えた など）
      長い文          1 文が 80 字を超える（コード、表、見出し、URL は除く）
      並べすぎ        1 文か 1 マスに「、」が 4 つ以上
      括弧の注記      文末の（〜の調査）（〜時点）のような出どころの注記
      よそを探させる  「付録の〜の印」「〜章の表」のように、読み手に別の場所を探させる言い方
      印と凡例        表のマスに同じ注記がくり返し付く、または「「〜」が付いた〜は」と印を文で説明している
      比喩の言葉      「本丸」「肝」「目玉」「柱」のような比喩のビジネス表現（引用の行は除く）
      硬い言葉        「正本」「帰結」のような、業務文書で常用しない語（引用の行は除く）
      箇条書きの後    箇条書きの直後に空行なしで段落が続く（Markdown がその段落を最後の項目に入れる）
      見つかったら「<file>:<行>: <指摘>」を 1 行ずつ出して exit 1
    TEXT

    USAGE_LINE = "lint: usage: lint.rb [--type <type>] [--repo <dir>] <file.md>..."

    def initialize(args, input: STDIN)
      @args = args
      @input = input
    end

    def call
      return show_usage if @args == ["-h"] || @args == ["--help"]
      kind, repo, names = parse_arguments
      return wrong_usage unless names
      found = names.map { |name| messages_for(name, kind, repo).each { puts it }.any? }
      found.any? ? 1 : 0
    rescue Errno::ENOENT => e
      warn "lint: #{e.message}"
      1
    end

    private

    def show_usage
      puts USAGE
      0
    end

    def wrong_usage
      warn USAGE_LINE
      1
    end

    def parse_arguments
      kind = repo = nil
      names = []
      rest = @args.dup
      until rest.empty?
        case (arg = rest.shift)
        when "--type"
          kind = rest.shift or return [nil, nil, nil]
        when "--repo"
          repo = rest.shift or return [nil, nil, nil]
        else
          names << arg
        end
      end
      [kind, repo, names.empty? ? ["-"] : names]
    end

    def messages_for(name, kind, repo)
      text = name == "-" ? @input.read.force_encoding("UTF-8") : File.read(name, encoding: "UTF-8")
      TextLint.new(name, text, repo:).messages + (kind ? TypeLint.new(name, kind, text).messages : [])
    end
  end
end
