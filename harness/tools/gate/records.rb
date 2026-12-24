require "digest"
require "fileutils"
require "json"
require "time"
require_relative "../lib/plan"
require_relative "failed"

class Gate::Records
  attr_reader :merge_log

  def self.at(common_dir) = new(File.join(common_dir, "gate"))

  def initialize(folder)
    @file = File.join(folder, "log.jsonl")
    @plan_reviews = File.join(folder, "plan-reviews")
    @merge_log = File.join(folder, "merge.log")
  end

  def add(outcome:, **entry)
    FileUtils.mkdir_p(File.dirname(@file))
    File.open(@file, "a") { it.write("#{JSON.generate({ time: Time.now.iso8601, outcome:, **entry })}\n") }
  rescue SystemCallError, IOError => e
    warn "could not write the record: #{e.message}"
  end

  def previous_attempt(plan_file, head, attempts)
    earlier = all.select { it["plan_file"] == plan_file }.flat_map { it["attempts"] }
    (earlier + attempts).reverse.find { it["findings"] && it["head"] == head }
  end

  def plan_review(plan_file)
    file = plan_review_file(plan_file)
    JSON.parse(File.read(file, encoding: "UTF-8")) if File.file?(file)
  end

  def keep_plan_review(plan_file, review)
    FileUtils.mkdir_p(@plan_reviews)
    File.write(plan_review_file(plan_file), JSON.generate(review))
  end

  def rows = all.empty? ? ["no records"] : all.reverse.map { row(it) }

  def readable(&on_error)
    return [] unless File.file?(@file)
    File.readlines(@file, chomp: true, encoding: "UTF-8").reject(&:empty?).each_with_index.filter_map do |line, index|
      JSON.parse(line).then { it if it.is_a?(Hash) }
    rescue StandardError => e
      on_error&.call("#{@file}:#{index + 1}", e.message)
      nil
    end
  rescue StandardError => e
    on_error&.call(@file, e.message)
    []
  end

  def passed_on(branch, &on_error) = readable(&on_error).reverse.select { it["branch"] == branch && it["outcome"] == "ok" }

  def screens(commit)
    found = all.reverse.find { it["commit"]&.start_with?(commit) }
    raise Gate::Failed, "no record: #{commit}" unless found
    found["attempts"].map { it["screen"] }.join
  end

  private

  def all = File.file?(@file) ? File.readlines(@file, chomp: true, encoding: "UTF-8").map { JSON.parse(it) } : []

  def row(record)
    mark = record["outcome"] == "ok" ? "✓ PASSED" : "✗ ABORTED"
    place = record["branch"].to_s.empty? ? record["worktree"] : record["branch"]
    "#{record['commit'].to_s[0, 7].ljust(7, '-')}  #{Plan.read(record['plan']).title}  #{mark} · attempt #{record["attempts"].size} · #{place}"
  end

  def plan_review_file(plan_file) = File.join(@plan_reviews, "#{Digest::SHA256.hexdigest(plan_file)}.json")
end
