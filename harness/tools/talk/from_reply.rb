require_relative "../lib/failure"
require_relative "report"

module Talk
  class FromReply
    Result = Data.define(:report, :replace)

    def initialize(markdown, inbox:)
      @markdown = markdown
      @inbox = inbox
    end

    def call
      report = parse(allow_existing: false)
      finish(report, @inbox.reply_action(report))
    rescue DuplicateWork => error
      report = parse(allow_existing: true)
      action = @inbox.reply_action(report)
      raise error if action == :new
      finish(report, action)
    end

    private

    def parse(allow_existing:) = Report.new(@markdown, work_names: @inbox.work_names, allow_existing:).to_h

    def finish(report, action)
      return nil if action == :skip
      Result.new(report:, replace: action == :replace)
    end
  end
end
