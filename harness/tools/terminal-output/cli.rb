require_relative "check"

module TerminalOutput
  class Cli
    USAGE = <<~TEXT
      check-terminal-output - list added lines that print Japanese text to the terminal
      usage: check-terminal-output
        prints "<file>:<line>: <line>" to stderr for each added line that passes Japanese text to an output command, then one line saying how to fix it, and exits 1. prints nothing and exits 0 if there are none.
        looks at every file that differs from HEAD (new files too, and renamed files as new files), or only the files listed in the environment variable GATE_FILES (one per line) if it is set. indentation-only changes are not added lines.
        only looks at a line that has an output command and a Japanese string literal on the same line. variables on other lines and heredocs are not followed.
        output commands: Ruby puts, warn, print, abort; shell echo, printf; Python print, sys.exit; JavaScript console.log, console.error.
        only Ruby, shell, Python and JavaScript files are looked at. files under test, tests, spec, specs, samples, examples or docs, and *_spec and *_test files, are not looked at. Japanese in variables on other lines is not reported.
    TEXT
    USAGE_LINE = "usage: check-terminal-output (check-terminal-output --help)"
    HINT = "Write terminal output in short English. Japanese stays for AI instructions, human documents, and app UI text."

    def initialize(args, env: ENV)
      @args = args
      @env = env
    end

    def call
      return show_usage if usage_asked?
      return wrong_usage unless @args.empty?
      findings = Check.new(@env).call
      findings.each { warn it }
      warn HINT unless findings.empty?
      findings.empty? ? 0 : 1
    rescue Failed => e
      warn "check-terminal-output: #{e.message}"
      1
    end

    private

    def usage_asked? = ["-h", "--help"].include?(@args.first)

    def show_usage
      puts USAGE
      0
    end

    def wrong_usage
      warn USAGE_LINE
      1
    end
  end
end
