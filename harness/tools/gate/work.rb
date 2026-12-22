require "json"
require_relative "../lib/plan"
require_relative "../lib/change"
require_relative "dotgate"
require_relative "records"

class Gate::Work
  attr_reader :repo, :records, :folder

  def initialize(folder = Dir.pwd)
    @folder = folder
    @repo = Repo.new(folder)
    @file = File.join(@repo.git_dir, "gate.json")
    @records = Gate::Records.new(File.join(@repo.common_dir, "gate"))
  end

  def dotgate = Gate::Dotgate.new(@repo.dir)

  def open? = File.exist?(@file)

  def open(plan_file, plan)
    now = @repo.tree_now
    carried = Change.new(@repo, from: "HEAD", tree: now).paths.reject { plan.in_scope?(it) }
    write("plan" => { "file" => plan_file, "text" => plan.text }, "base" => @repo.head, "opened_tree" => now, "carried" => carried, "attempts" => [], "passed" => nil, "approved_comments" => [])
  end

  def close(outcome, change)
    @records.add(outcome:, commit: (@repo.head if outcome == "ok"), plan: plan.text, plan_file:, base:, branch: @repo.branch, worktree: @repo.dir, files: change.paths, attempts:)
    File.delete(@file)
  end

  def discard = File.delete(@file)

  def plan = Plan.read(read["plan"]["text"])
  def plan_file = read["plan"]["file"]
  def plan_now = (Plan.read(File.read(plan_file, encoding: "UTF-8")) if File.file?(plan_file))
  def base = read["base"]
  def carried = read["carried"]
  def attempts = read["attempts"]
  def approved_comments = read["approved_comments"]

  def failures = attempts.count { it["failed"] }

  def change
    raise Gate::Failed, "HEAD moved (start #{base[0, 7]}, now #{@repo.head[0, 7]})" unless @repo.head == base
    touched = carried & Change.new(@repo, from: read["opened_tree"], tree: @repo.tree_now).paths
    raise Gate::Failed, "touched carried-in files: #{touched.join(', ')}" unless touched.empty?
    own_change
  end

  def own_change
    paths = carried.is_a?(Hash) ? carried.keys : carried
    Change.new(@repo, from: "HEAD", tree: @repo.tree_without(paths, @repo.tree_now))
  end

  def previous_attempt = @records.previous_attempt(plan_file, base, attempts)&.then { it if @repo.try("cat-file", "-e", it["tree"].to_s) }

  def approve_comments(comments) = write(read.merge("approved_comments" => comments))
  def add_attempt(attempt) = write(read.merge("attempts" => attempts + [attempt]))
  def pass(change) = write(read.merge("passed" => change && proof(change)))
  def passed? = !read["passed"].nil?
  def passed_as?(change) = read["passed"] == proof(change)

  def proof(change) = [change.tree, plan_now&.text, dotgate.text]

  private

  def read
    raise Gate::Failed, "gate is not open (gate start)" unless open?
    JSON.parse(File.read(@file, encoding: "UTF-8"))
  end

  def write(data) = File.write(@file, JSON.pretty_generate(data))
end
