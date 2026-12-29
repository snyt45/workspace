require_relative "failed"
require_relative "label"

module Talk
  class WorkLine
    LINE = /\A(?<new>新しい)?作業[:：](?<name>.*?)(?<done>、終了)?[ \t]*\z/
    NAME_WIDTH = 12
    FORMS = "「新しい作業: 名前」か「作業: 名前」"

    def initialize(line, known:)
      @match = line.to_s.match(LINE)
      @known = known
    end

    def to_h
      refuse("題の次の行に、作業の名前がありません。#{FORMS}を書いてください\n#{known_list}") unless @match
      { "topic" => @match[:new] ? new_name : known_name, "done" => (true if @match[:done]) }.compact
    end

    private

    def new_name
      refuse("作業の名前がありません。「新しい作業: 名前」の形で書いてください") if name.empty?
      refuse_long
      refuse("作業「#{name}」はもうあります。「作業: #{name}」で書いてください") if found
      name
    end

    def known_name
      found or refuse("作業「#{name}」はありません。今ある名前で書くか、「新しい作業: 名前」にしてください\n#{known_list}")
    end

    def refuse_long
      size = Label.width(name)
      return if size <= NAME_WIDTH
      refuse("作業の名前は#{NAME_WIDTH}字までにしてください（今#{format('%g', size)}字: #{name}）")
    end

    def name = Label.plain(@match[:name])
    def found = @known.find { Label.plain(it) == name }

    def known_list
      return "今ある作業はありません" if @known.empty?
      ["今ある作業（新しい順）:", *@known.map { "- #{it}" }].join("\n")
    end

    def refuse(message) = raise(Failed, message)
  end
end
