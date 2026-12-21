require "diff/lcs"
require_relative "../../spec_helper"
require_relative "spec_md"
require_relative "spec_md_world"

def starting_state_of(spec_file)
  file = File.join(File.dirname(spec_file), "starting_state.rb")
  Module.new.tap { it.module_eval(File.read(file), file) }::StartingState
end

def screen_diff(expected, actual)
  Diff::LCS.sdiff(expected, actual).flat_map do |change|
    case change.action
    when "=" then ["  #{change.old_element}"]
    when "-" then ["- #{change.old_element}"]
    when "+" then ["+ #{change.new_element}"]
    else ["- #{change.old_element}", "+ #{change.new_element}"]
    end
  end
end

def mismatch(message) = raise(RSpec::Expectations::ExpectationNotMetError, message)

HARNESS = File.expand_path("../..", __dir__)
parts = ENV.fetch("PARTS", "*").split
spec_files = parts.flat_map { Dir[File.join(HARNESS, "{skills,tools,guardrails}", it, "spec.md")] }.uniq.sort

spec_files.each do |spec_file|
  spec = SpecMd.new(spec_file)
  starting_state = starting_state_of(spec_file)

  RSpec.describe(File.dirname(spec_file).delete_prefix("#{HARNESS}/")) do
    it("書き方") do
      mismatch("書き方が決まりに合わない（行番号: 理由: 文）\n#{spec.problems.sort_by { it.to_i }.join("\n")}") unless spec.problems.empty?
    end

    spec.rules.each do |rule|
      describe(rule.sentence) do
        rule.examples.each do |example|
          it "spec.md:#{example.line}" do
            world = starting_state.new(example.state)
            screen = world.replay(example)
            mismatch("spec.md:#{example.line} の例と、実際の画面が違う（- が spec.md、+ が実際）\n#{screen_diff(example.text, screen).join("\n")}") unless screen == example.text
            mismatch("失敗した（exit が 0 でない）のに標準出力に出ている。理由は標準エラー出力へ出す: #{world.failed_with_stdout.join(' / ')}") unless world.failed_with_stdout.empty?
          ensure
            world&.cleanup
          end
        end
      end
    end
  end
end
