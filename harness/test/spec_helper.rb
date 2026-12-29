require_relative "requirement_sentence"

SHARED_FOLDERS = %w[test lib]

def RSpec.part(&)
  path = File.expand_path(caller_locations(1, 1).first.path)
  folder = File.dirname(path).delete_prefix(File.dirname(__dir__)).delete_prefix("/")
  file_name = File.basename(path, "_spec.rb")
  folder = file_name if folder == "test"
  part_name = SHARED_FOLDERS.include?(File.basename(folder)) ? file_name : File.basename(folder)
  RSpec.describe(folder, part: true, part_name:, &)
end

RSpec.configure do |c|
  c.alias_example_group_to :requirement, requirement: true
  c.fail_if_no_examples = true

  # 理由: harness/test/run が「何番目の組/組の数」を渡した時は、例を順に1つずつ組へ配り、自分の組だけを流す。例が起こす入れ子の rspec には伝えないので消す
  if (shard = ENV.delete("SHARD"))
    number, count = shard.split("/").map(&:to_i)
    order = nil
    c.filter_run_including scoped_id: ->(scoped_id, metadata) {
      order ||= RSpec.world.example_groups.flat_map(&:descendants).flat_map(&:examples).map(&:id).each_with_index.to_h
      order.fetch("#{metadata[:rerun_file_path]}[#{scoped_id}]") % count == number
    }
    c.silence_filter_announcements = true
    c.fail_if_no_examples = number.zero?
  end

  c.before(:suite) do
    groups = RSpec.world.example_groups.flat_map(&:descendants)
    empty = groups.select { it.metadata[:requirement] && it.examples.empty? }
    loose = groups.select { it.metadata[:part] && !it.metadata[:requirement] }.flat_map(&:examples)
    badly_worded = groups.select { it.metadata[:requirement] }.flat_map { wording_problems(it) }
    problems = badly_worded + empty.map { "requirement without any it: #{it.description} (#{it.location})" } +
               loose.map { "it outside a requirement: #{it.full_description} (#{it.location})" }
    raise problems.join("\n") unless problems.empty?
  end
end

def wording_problems(group)
  part = group.metadata[:part_name]
  return ["requirement outside RSpec.part: #{group.description} (#{group.location})"] unless part
  RequirementSentence.new(group.description, part).problems.map { "requirement wording: #{part}: #{it}: #{group.description} (#{group.location})" }
end
