class RequirementSentence
  POINTING_WORDS = /その|それ(?!ぞれ)|そこ|そう|この|これ|ここ|あの|あれ/
  MAX_SIZE = 80

  def initialize(sentence, part)
    @sentence = sentence
    @part = part
  end

  def problems
    [missing_subject, pointing_word, too_long].compact
  end

  private

  attr_reader :sentence, :part

  def missing_subject = ("主語「#{part} は」が無い" unless sentence.include?("#{part} は"))
  def pointing_word = ("指す言葉「#{sentence[POINTING_WORDS]}」" if sentence.match?(POINTING_WORDS))
  def too_long = ("#{sentence.size}字（#{MAX_SIZE}字まで）" if sentence.size > MAX_SIZE)
end
