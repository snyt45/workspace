class SpecMd
  Example = Data.define(:kind, :text, :state, :line)
  Rule = Data.define(:sentence, :examples, :line)
  Fence = Struct.new(:kind, :lines, :opened_at)

  POINTING_WORDS = /その|それ|そこ|そう|この|これ|ここ|あの|あれ/
  MAX_SENTENCE_SIZE = 80
  CONDITION_ENDING = "場合"
  FIRST_LINE_OF = { "console" => /\A\$ /, "hook" => /\A(止まる|通る|知らせて通る|確認を出す|差し戻す) / }
  FIRST_LINE_MEANING = { "console" => "「$ 」", "hook" => "「止まる」「通る」「知らせて通る」「確認を出す」「差し戻す」のどれか" }

  attr_reader :part, :rules, :problems

  def initialize(file)
    @rules, @problems = [], []
    @fence = nil
    @base_state = @state = []
    File.readlines(file, chomp: true).each.with_index(1) { |line, number| read(line, number) }
    problems << "#{@fence.opened_at}: 閉じていない枠" if @fence
    rules.each { check(it) }
  end

  private

  def read(line, number)
    if @fence
      line == "```" ? close_fence(number) : @fence.lines << line
    elsif line.start_with?("```") then @fence = Fence.new(line.delete_prefix("```"), [], number)
    elsif line.start_with?("## ") then open_rule(line.delete_prefix("## "), number)
    elsif line.start_with?("# ") then @part = line.delete_prefix("# ")
    elsif stray?(line) then problems << "#{number}: 規則と例のほかの文: #{line}"
    end
  end

  def stray?(line) = !line.empty? && rules.any? && !line.end_with?(CONDITION_ENDING)

  def open_rule(sentence, number)
    rules << Rule.new(sentence, [], number)
    @state = @base_state
  end

  def close_fence(number)
    fence, @fence = @fence, nil
    case fence.kind
    when "状態" then rules.empty? ? @base_state = fence.lines : @state = fence.lines
    when *FIRST_LINE_OF.keys then add_example(fence)
    else problems << "#{fence.opened_at}: 知らない枠 #{fence.kind}"
    end
  end

  def add_example(fence)
    return problems << "#{fence.opened_at}: 規則の前に例がある" if rules.empty?
    problems << "#{fence.opened_at}: 例の最初の行が#{FIRST_LINE_MEANING[fence.kind]}で始まらない" unless fence.lines.first&.match?(FIRST_LINE_OF[fence.kind])
    rules.last.examples << Example.new(fence.kind, fence.lines, @state, fence.opened_at + 1)
  end

  def check(rule)
    found = []
    found << "例が無い" if rule.examples.empty?
    found << "主語「#{part} は」が無い" unless rule.sentence.include?("#{part} は")
    found << "指す言葉「#{rule.sentence[POINTING_WORDS]}」" if rule.sentence.match?(POINTING_WORDS)
    found << "#{rule.sentence.size}字（#{MAX_SENTENCE_SIZE}字まで）" if rule.sentence.size > MAX_SENTENCE_SIZE
    found.each { problems << "#{rule.line}: #{it}: #{rule.sentence}" }
  end
end
