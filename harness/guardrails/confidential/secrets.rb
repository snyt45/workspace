require "json"
require "open3"
require "tmpdir"
require_relative "report"

module Confidential
  class Secrets
    FLAGS = ["--redact", "--no-banner", "--no-color", "-l", "error", "--exit-code", "1", "-f", "json"].freeze

    def initialize(mode, targets, root, report)
      @mode = mode
      @targets = targets
      @root = root
      @report = report
    end

    def call
      runs.each { run_gitleaks(it) }
    end

    private

    def runs
      case @mode
      when "staged" then [["git", "--staged"]]
      when "range" then [["git", "--log-opts", ["--diff-merges=remerge", *@targets, "--"].join(" ")]]
      when "tracked" then changed_files.map { ["dir", it] }
      else @targets.map { ["dir", it] }
      end
    end

    def changed_files
      out, = Open3.capture3("git", "-C", @root, "diff", "HEAD", "--name-only", "--diff-filter=AM")
      out.lines(chomp: true).map { File.join(@root, it) }.select { File.file?(it) }
    end

    def run_gitleaks(args)
      Dir.mktmpdir("confidential-scan") do |tmp|
        output = File.join(tmp, "report.json")
        _, err, status = Open3.capture3("gitleaks", args.first, *FLAGS, "-r", output, *args.drop(1), chdir: @root)
        case status.exitstatus
        when 0 then nil
        when 1 then JSON.parse(File.read(output)).each { @report.found(finding_of(it)) }
        else @report.not_checked("gitleaks が失敗したので、秘匿情報は調べなかった（#{err.lines.last.to_s.strip}）")
        end
      end
    rescue Errno::ENOENT
      @report.not_checked("gitleaks is not installed, so secrets were not checked (mise use -g gitleaks)")
    end

    def finding_of(leak)
      file = leak["File"].to_s.delete_prefix("#{@root}/")
      Report::Finding.new("secret", "secret\t#{leak['Fingerprint']}", "#{file}:#{leak['StartLine']}（#{leak['RuleID']}）")
    end
  end
end
