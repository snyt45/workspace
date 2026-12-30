require_relative "support"
require_relative "records"
require_relative "report"

module HarnessTrend
  class Cli
    USAGE = <<~TEXT
      usage: harness-trend <前の期間> <後の期間>
        期間: YYYY-MM-DD..YYYY-MM-DD（JST、両端を含む）または YYYY-MM-DD
        速さ・やり直し・聞いた回数・費用・質の5項目について、前の数と後の数、件数、判定を、仕事と道具に分けて出す。判定は仕事（toypo-api）の数だけで出す。記録を読めない時は、読めなかった物の名前を出して 1 で終わる。
    TEXT
    def initialize(argv) = @argv = argv
    def call
      if @argv.include?("--help") || @argv.include?("-h")
        puts USAGE
        return 0
      end
      return usage_error unless @argv.size == 2
      periods = @argv.map { |text| Period.parse(text) }
      records = Records.new(periods).call
      return report_errors(records.errors) unless records.errors.empty?
      Report.new(periods, records).call
      0
    rescue ArgumentError => e
      warn "期間の形が違う: #{e.message}"
      usage_error
    end
    private
    def usage_error = (warn(USAGE) || 1)
    def report_errors(errors)
      errors.uniq.each { |name| warn "読めない記録: #{name}" }
      1
    end
  end
end
