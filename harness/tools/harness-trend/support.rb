require "date"
require "json"
require "time"

module HarnessTrend
  module Repos
    NAMES = { "toypo-api" => { dir: ["work", "toypo-api"], group: "work" }, "dotfiles" => { dir: [".dotfiles"], group: "tools" },
              "herdr-mods" => { dir: ["work", "herdr-mods"], group: "tools" } }.freeze
    ALL, GROUPS = NAMES.keys.freeze, NAMES.transform_values { |info| info[:group] }.freeze
    module_function
    def dir(name) = File.join(Dir.home, *NAMES.fetch(name)[:dir])
  end
  class Period
    JST = "+09:00"
    attr_reader :from_day, :to_day
    def self.parse(text)
      from_text, to_text = text.include?("..") ? text.split("..", 2) : [text, text]
      new(Date.iso8601(from_text), Date.iso8601(to_text))
    end
    def self.jst_day(time) = time.getlocal(JST).to_date
    def initialize(from_day, to_day)
      raise ArgumentError, "period is reversed: #{from_day}..#{to_day}" if to_day < from_day
      @from_day, @to_day = from_day, to_day
    end
    def label = "#{from_day}..#{to_day}"
    def day_list = (from_day..to_day).to_a
    def include?(time) = self.class.jst_day(time).between?(from_day, to_day)
  end
  module Rules
    LIMITS = { min_items: 30, min_bucket_items: 8, min_bucket_coverage: 0.8, min_ok_days: 7, ratio_change: 0.2, quality_change: 0.05,
               tolerance: 1e-9, rounds: 2000, seed: 20261231, tails: [0.05, 0.95], bucket_edges: [50, 300], quality_window: 7 * 24 * 60 * 60 }.freeze
    WEIGHTS = { input: 1.0, output: 5.0, cache_read: 0.1, cache_write: 1.25 }.freeze
    GATE_START_WINDOW = 48 * 60 * 60
    module_function
    def limit(key) = LIMITS.fetch(key)
    def weighted_tokens(input, output, cache_read, cache_write) = input * WEIGHTS[:input] + output * WEIGHTS[:output] + cache_read * WEIGHTS[:cache_read] + cache_write * WEIGHTS[:cache_write]
    def bucket_of(changed_lines) = limit(:bucket_edges).index { |edge| changed_lines <= edge } || limit(:bucket_edges).size
  end
  module Numbers
    module_function
    def median(values)
      sorted = values.compact.sort
      return nil if sorted.empty?
      middle = sorted.size / 2
      sorted.size.odd? ? sorted[middle].to_f : (sorted[middle - 1] + sorted[middle]) / 2.0
    end
    def mean(values) = values.compact.then { |present| present.empty? ? nil : present.sum.fdiv(present.size) }
    def rate(flags) = flags.empty? ? nil : flags.count(true).fdiv(flags.size)
    def interval(values) = (sorted = values.sort; Rules.limit(:tails).map { |fraction| sorted[((sorted.size - 1) * fraction).round] })
  end
  module Json
    module_function
    def parse(line) = (JSON.parse(line) rescue nil)
    def time(value) = ((value.is_a?(String) ? Time.iso8601(value) : nil) rescue nil)
    def day(time) = Period.jst_day(time).to_s
  end
end
