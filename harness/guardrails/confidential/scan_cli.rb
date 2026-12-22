require "json"
require "open3"
require_relative "report"
require_relative "secrets"
require_relative "internal_words"

module Confidential
  class ScanCli
    USAGE = <<~TEXT
      scan - guardrails/confidential の判定。git の差分やファイルに、秘匿情報と社外秘が入っていないか調べる（git のリポジトリの中で打つ）
      usage:
        scan staged                ステージした差分
        scan tracked               変えた追跡ファイル（commit -a で入る物）
        scan range <範囲>...       git log に渡す範囲の引数（例: origin/main..HEAD、feature --not --remotes=origin）
        scan files [<ファイル>...]  作業ツリーのファイルそのもの（未追跡も。消えたファイルは飛ばす）

        秘匿情報  gitleaks に任せる。ファイル・行・種類だけ返し、値は返さない
        社外秘    リポジトリが公開のときだけ、CONFIDENTIAL_WORDS（既定は同じフォルダの internal-words。1行1語の正規表現）で調べる
      見つけた物は、1行1件の JSON（kind・key・text）を標準出力に出す。調べなかった理由は標準エラーに出す
      終了コード  0 見つからない  1 見つけた  2 秘匿情報を調べられなかった（gitleaks が無い・失敗）  3 git のリポジトリの外  64 使い方の間違い
    TEXT

    EXTRA_PATH = [File.join(Dir.home, ".local/share/mise/shims"), "/opt/homebrew/bin"].join(":")
    OUTSIDE_REPOSITORY = 3
    WRONG_USAGE = 64

    def initialize(args)
      @mode, *@rest = args
    end

    def call
      return show_usage if usage_asked?
      return fail_with("usage: scan staged|tracked|range <範囲>...|files [<ファイル>...] (scan --help)", WRONG_USAGE) unless usable?

      extend_path
      return fail_with("outside a git repository", OUTSIDE_REPOSITORY) unless root
      scan.tap { print_report(it) }.exit_code
    end

    private

    def usage_asked? = %w[-h --help].include?(@mode)

    def show_usage
      puts(USAGE)
      0
    end

    def usable?
      %w[staged tracked].include?(@mode) && @rest.empty? || @mode == "range" && !@rest.empty? || @mode == "files"
    end

    def fail_with(message, code)
      warn "scan: #{message}"
      code
    end

    def extend_path
      ENV["PATH"] = [ENV["PATH"], EXTRA_PATH].compact.join(":")
    end

    def root
      @root ||= begin
        out, _, status = Open3.capture3("git", "rev-parse", "--show-toplevel")
        status.success? ? out.strip : nil
      end
    end

    def scan
      Report.new.tap do |report|
        Secrets.new(@mode, targets, root, report).call
        InternalWords.new(@mode, targets, root, report).call
      end
    end

    def targets
      @mode == "files" ? @rest.map { File.expand_path(it) }.select { File.file?(it) } : @rest
    end

    def print_report(report)
      report.findings.each { puts JSON.generate(it.to_h) }
      report.notes.each { warn it }
    end
  end
end
