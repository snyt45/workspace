require_relative "requirement_sentence"

SHARED_FOLDERS = %w[test lib]

def RSpec.part(&)
  path = File.expand_path(caller_locations(1, 1).first.path)
  folder = File.dirname(path).delete_prefix(File.dirname(__dir__)).delete_prefix("/")
  file_name = File.basename(path, "_spec.rb")
  folder = file_name if folder.empty? || folder == "test"
  part_name = SHARED_FOLDERS.include?(File.basename(folder)) ? file_name : File.basename(folder)
  RSpec.describe(folder, part: true, part_name:, &)
end

RSpec.configure do |c|
  c.alias_example_group_to :requirement, requirement: true
  c.fail_if_no_examples = true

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
