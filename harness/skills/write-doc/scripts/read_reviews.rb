#!/opt/homebrew/opt/ruby/bin/ruby
require "json"
require "shellwords"
require_relative "../../../tools/lib/ask_ai"

USAGE = <<~TEXT
  read_reviews.rb - 初見の読み手と、実例と順番を見る読み手を、呼んだ側の会話が届かない別の claude -p で並べて走らせる
  usage: read_reviews.rb < input

  入力は1行の JSON。「モデル」と、「ページのファイル」か「文書のファイル」が要る。
  出力は1行の JSON: {"tool":"read_reviews","count":指摘の数,"fresh_eyes":答えか null,"examples_order":答えか null,"errors":[]}
  読めなかった読み手は1回だけ読み直し、それでも読めなければ null
TEXT

class ReadReviews
  PROMPTS = File.expand_path("../prompts", File.dirname(File.realpath(__FILE__)))
  SECONDS = Float(ENV.fetch("READ_REVIEWS_SECONDS", 200))
  ATTEMPTS = 2

  STRING = { type: "string" }
  FINDING = { type: "object", properties: { kind: { type: "string", enum: %w[example order] }, quote: STRING, why: STRING }, required: %w[kind quote why] }
  STOP = { type: "object", properties: { kind: { type: "string", enum: %w[stop noise flow shape] }, quote: STRING, why: STRING }, required: %w[kind quote why] }
  SECTION = { type: "object", properties: { title: STRING, answer: STRING, quote: STRING, missing: STRING }, required: %w[title answer quote missing] }

  def self.schema(properties)
    { type: "object", properties: { page_read: { type: "boolean" }, **properties }, required: ["page_read", *properties.keys.map(&:to_s)] }
  end

  VALUES = ["ページが答える問い", "この文書の読み手", "節ごとの問い"]
  READERS = {
    "fresh_eyes" => {
      schema: schema(sections: { type: "array", items: SECTION }, stops: { type: "array", items: STOP }),
    },
    "examples_order" => {
      schema: schema(findings: { type: "array", items: FINDING }),
    },
  }

  def initialize(input)
    @values = JSON.parse(input)
    @errors = []
  rescue JSON::ParserError
    abort "read_reviews: 入力が JSON ではありません"
  end

  def call
    document
    model
    reviews = READERS.keys.to_h { |name| [name, Thread.new { review(name) }] }.transform_values(&:value)
    count = reviews.dig("fresh_eyes", "stops").to_a.size + reviews.dig("examples_order", "findings").to_a.size
    { tool: "read_reviews", count:, **reviews.transform_keys(&:to_sym), errors: @errors }
  end

  private

  def model = @values["モデル"] || abort("read_reviews: 入力に「モデル」が要ります")

  def document
    @document ||= page? ? read("ページのファイル").gsub(%r{<(style|script)\b.*?</\1>}m, "") : read("文書のファイル")
  end

  def page? = @values.key?("ページのファイル")

  def read(key)
    path = @values[key]
    abort "read_reviews: 入力の「#{key}」が読めません: #{path}" unless path && File.file?(path) && !File.zero?(path)

    File.read(path, encoding: "UTF-8")
  end

  def review(name)
    reader = READERS.fetch(name)
    ATTEMPTS.times do
      answer = AskAi.call(prompt(name), seconds: SECONDS, command: command(reader), label: name)
      return answer if readable?(answer, reader)

      @errors << "#{name}: 読めなかったか、形の違う答え"
    rescue AskAi::Error => e
      @errors << e.message[0, 200]
    end
    nil
  end

  def readable?(answer, reader)
    lists = reader[:schema][:required] - ["page_read"]
    answer.is_a?(Hash) && lists.all? { answer[it].is_a?(Array) } && answer["page_read"] != false
  end

  def prompt(name)
    role = if name == "examples_order" then "review-examples-order"
           else page? ? "fresh-eyes-page" : "fresh-eyes-document"
           end
    values = VALUES.filter_map { |value| "- #{value}:\n#{@values[value]}" if @values[value] }
    [File.read(File.join(PROMPTS, "#{role}.md"), encoding: "UTF-8"), "今回の値:", *values, "- 文書:\n---\n#{document}\n---"].join("\n")
  end

  def command(reader)
    ENV.fetch("READ_REVIEWS_COMMAND") do
      "claude -p --safe-mode --no-session-persistence --model #{Shellwords.escape(model)} --tools '' " \
        "--output-format json --json-schema #{Shellwords.escape(JSON.generate(reader[:schema]))}"
    end
  end
end

if ARGV == ["-h"] || ARGV == ["--help"]
  puts USAGE
else
  abort "read_reviews: usage: read_reviews.rb < input" unless ARGV.empty?
  puts JSON.generate(ReadReviews.new($stdin.read.force_encoding("UTF-8")).call)
end
