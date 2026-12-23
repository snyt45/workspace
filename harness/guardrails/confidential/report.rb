require "json"

module Confidential
  class Report
    Finding = Data.define(:kind, :key, :text)
    Unchecked = Data.define(:note, :fix)

    attr_reader :findings, :notes, :unchecked

    def initialize
      @findings = []
      @notes = []
      @unchecked = []
    end

    def found(finding) = @findings << finding

    def note(text) = @notes << text

    def not_checked(text, fix = nil)
      note(text)
      @unchecked << Unchecked.new(text, fix)
    end

    def unchecked? = !@unchecked.empty?

    def problems = findings.map(&:text) + (unchecked? ? notes : [])
  end
end
