require_relative "spec_helper"
require_relative "sandbox"

RSpec.describe "harness/test/run" do
  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

  def part(body, name: "p")
    sandbox.copy_test_runner
    write_part("tools", name, body)
  end

  def write_part(kind, name, body)
    sandbox.write("harness/#{kind}/#{name}/#{name}_spec.rb", "require_relative \"../../test/spec_helper\"\n\nRSpec.part do\n#{body}end\n")
  end

  def run_tests(*args, verbose: true, chdir: sandbox.root, env: {}) = sandbox.run([sandbox.path("harness/test/run"), *(verbose ? ["--verbose"] : []), *args], chdir:, env:)

  let(:passing) do
    <<~RUBY
      requirement "p は、先の仕様" do
        it("first") { expect(1).to eq 1 }
        it("second") { expect(2).to eq 2 }
      end

      requirement "p は、人が見る仕様" do
        it("画面を見て決める", skip: "人が見るしかない") { }
      end
    RUBY
  end

  it "落ちた例があれば、落ちた例の名前を出して exit 1 で終わる" do
    part(passing + "\nrequirement \"p は、後の仕様\" do\n  it(\"落ちるほう\") { expect(1).to eq 2 }\nend\n")
    result = run_tests(verbose: false)
    expect(result.exit_code).to eq 1
    expect(result.stdout).to include("落ちるほう")
  end

  def numbered(range, name: "p", failing: nil)
    examples = range.map { "  it(\"例#{it}\") { File.write(#{sandbox.path('ran').inspect}, \"#{it}\\n\", mode: \"a\"); expect(#{it == failing}).to eq false }\n" }
    "requirement \"#{name} は、多い仕様\" do\n#{examples.join}end\n"
  end

  def numbers_ran = sandbox.read("ran").lines.map(&:to_i).sort

  it "組の1つで例が落ちると、落ちた例の名前・場所・中身を出し、部品を1回だけ数えて exit 1" do
    part(numbered(1..40, failing: 23))
    result = run_tests(verbose: false)
    expect(result.exit_code).to eq 1
    expect(result.stdout).to start_with("p 40 examples, 1 failure\n\nFailures:\n")
    expect(result.stdout).to include("多い仕様 例23").and include("p_spec.rb:27").and include("expected: false")
    expect(result.stdout).to end_with("1 parts, 40 examples, 1 failed\nfailed parts: p\n")
    expect(numbers_ran).to eq (1..40).to_a
  end

  it "--changed を付けると、GATE_FILES の変わったファイルが入る部品だけ走らせ、部品に入らないファイルは無視する" do
    part(passing)
    write_part("guardrails", "q", "  requirement(\"q は、別の仕様\") { it(\"x\") { expect(1).to eq 1 } }\n")
    result = run_tests("--changed", env: { "GATE_FILES" => "harness/guardrails/q/other.rb\nharness/README.md\nlib/x.rb" })
    expect(result.exit_code).to eq(0), result.output
    expect(result.stdout).to include("changed parts: q\n").and include("別の仕様")
    expect(result.stdout).not_to include("先の仕様")
  end

end
