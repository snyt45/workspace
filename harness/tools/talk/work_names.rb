require_relative "label"

module Talk
  class WorkNames
    def self.same?(one, other) = Label.plain(one) == Label.plain(other)

    def initialize(names)
      @names = names.uniq
    end

    def find(name) = @names.find { self.class.same?(it, name) }

    def list(heading = "今ある作業")
      return "#{heading}はありません" if @names.empty?
      ["#{heading}（新しい順）:", *@names.map { "- #{it}" }].join("\n")
    end
  end
end
