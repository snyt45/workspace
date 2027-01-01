require_relative "../lib/failure"
require_relative "label"
require_relative "work_names"

module Talk
  DuplicateWork = Class.new(Failure)

  class WorkLine
    LINE = /\A(?<new>新しい)?作業[:：](?<name>.*?)(?<done>、終了)?[ \t]*\z/
    NAME_WIDTH = 12
    FORMS = "「新しい作業: 名前」か「作業: 名前」"

    def initialize(line, known:, allow_existing: false)
      @match = line.to_s.match(LINE)
      @known = known
      @allow_existing = allow_existing
    end

    def to_h
      refuse("題の次の行に、作業の名前がありません。#{FORMS}を書いてください\n#{@known.list}") unless @match
      { "topic" => @match[:new] ? new_name : known_name, "done" => (true if @match[:done]) }.compact
    end

    private

    def new_name
      refuse("作業の名前がありません。「新しい作業: 名前」の形で書いてください") if name.empty?
      refuse_long
      return found if found && @allow_existing
      raise DuplicateWork, "作業「#{name}」はもうあります。「作業: #{name}」で書いてください" if found
      name
    end

    def known_name
      found or refuse("作業「#{name}」はありません。今ある名前で書くか、「新しい作業: 名前」にしてください\n#{@known.list}")
    end

    def refuse_long
      size = Label.width(name)
      return if size <= NAME_WIDTH
      refuse("作業の名前は#{NAME_WIDTH}字までにしてください（今#{format('%g', size)}字: #{name}）")
    end

    def name = Label.plain(@match[:name])
    def found = @known.find(name)

    def refuse(message) = raise(Failure, message)
  end
end
