require "json"

module Confidential
  class Report
    Finding = Data.define(:kind, :key, :text)

    attr_reader :findings, :notes

    def initialize
      @findings = []
      @notes = []
      @unchecked = false
    end

    def found(finding) = @findings << finding

    def note(text) = @notes << text

    def not_checked(text)
      note(text)
      @unchecked = true
    end

    def problems = findings.map(&:text) + (@unchecked ? notes : [])

    def exit_code
      return 1 unless @findings.empty?
      @unchecked ? 2 : 0
    end
  end
end
