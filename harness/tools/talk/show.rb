require "io/console"
require_relative "browser"
require_relative "failed"
require_relative "shown_report"

module Talk
  class Show
    def initialize(path, question: nil, browser: Browser.new)
      @report = ShownReport.new(path)
      @browser = browser
      @question = question
    end

    def call
      @browser.show(@report.url(@question), report_folder: @report.folder)
      0
    rescue Failed, SystemCallError => e
      show_text(e.message)
      1
    rescue SignalException => e
      128 + e.signo
    end

    private

    def show_text(reason)
      puts "talk: #{reason.lines.first.to_s.strip}", ""
      puts body
      puts "", "（キーを押すと閉じます）"
      $stdout.flush
      wait_for_key
    end

    def body
      @report.markdown
    rescue Failed
      ""
    end

    def wait_for_key = $stdin.tty? ? $stdin.getch : $stdin.read(1)
  end
end
