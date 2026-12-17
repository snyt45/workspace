RSpec.configure do |c|
  c.alias_example_group_to :part, part: true
  c.alias_example_group_to :requirement, requirement: true
  c.fail_if_no_examples = true

  c.before(:suite) do
    groups = RSpec.world.example_groups.flat_map(&:descendants)
    empty = groups.select { it.metadata[:requirement] && it.examples.empty? }
    loose = groups.select { it.metadata[:part] && !it.metadata[:requirement] }.flat_map(&:examples)
    problems = empty.map { "it が1つも無い requirement: #{it.description} (#{it.location})" } +
               loose.map { "requirement の外の it: #{it.full_description} (#{it.location})" }
    raise problems.join("\n") unless problems.empty?
  end
end
