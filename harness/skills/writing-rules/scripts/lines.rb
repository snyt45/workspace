module Lint
  module Lines
    HEADING = /\A[[:space:]]*(#|\*\*|<b>)/

    module_function

    def label(line) = line.gsub(%r{[#*<>/b[:space:]]}, "")
    def lines(text) = text.split(/\r\n|\r|\n/)
    def lstripped(line) = line.sub(/\A[[:space:]]+/, "")
    def blank?(line) = line.match?(/\A[[:space:]]*\z/)
  end
end
