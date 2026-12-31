require_relative "../lib/plan"
require_relative "../lib/plan_list_format"

class Gate::Tick
  def initialize(records) = @records = records

  def call(branch, commits)
    passed = @records.passed_on(branch) { |at, reason| puts "unreadable record: #{at}: #{reason}" }
    newest = {}
    commits.each do |hash, subject|
      record = passed.find { Plan.read(it["plan"].to_s).title == subject }
      newest[record["plan_file"].to_s] = hash if record
    end
    newest.each { |plan_file, hash| tick(plan_file, hash) }
  end

  private

  def tick(plan_file, hash)
    list = "#{File.dirname(plan_file)}.md"
    number = PlanListFormat.number_in(plan_file)
    lines = File.read(list, encoding: "UTF-8").lines
    item, index = item_of(number, lines)
    return puts("not ticked: #{plan_file} (no line #{number || 'number in the file name'} in #{list})") unless item
    return if item.done
    lines[index] = PlanListFormat.tick(lines[index], hash)
    File.write(list, lines.join)
    puts "ticked: #{number} in #{list}"
  rescue SystemCallError, IOError, ArgumentError => e
    puts "not ticked: #{plan_file} (#{e.message.lines.first.strip})"
  end

  def item_of(number, lines)
    PlanListFormat.section(lines).to_a.each do |line, index|
      item = PlanListFormat.item(line)
      return [item, index] if item && item.number == number
    end
    nil
  end
end
