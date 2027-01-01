def RSpec.part(&)
  path = File.expand_path(caller_locations(1, 1).first.path)
  folder = File.dirname(path).delete_prefix(File.dirname(__dir__)).delete_prefix("/")
  file_name = File.basename(path, "_spec.rb")
  folder = file_name if folder == "test"
  RSpec.describe(folder, part: true, &)
end

RSpec.configure do |c|
  c.alias_example_group_to :requirement, requirement: true
  c.fail_if_no_examples = true

  c.before(:suite) do
    groups = RSpec.world.example_groups.flat_map(&:descendants)
    empty = groups.select { it.metadata[:requirement] && it.examples.empty? }
    loose = groups.select { it.metadata[:part] && !it.metadata[:requirement] }.flat_map(&:examples)
    problems = empty.map { "requirement without any it: #{it.description} (#{it.location})" } +
               loose.map { "it outside a requirement: #{it.full_description} (#{it.location})" }
    raise problems.join("\n") unless problems.empty?
  end
end

