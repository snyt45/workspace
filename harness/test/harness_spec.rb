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

  it "通常で落ちた時は、落ちた例の名前・場所・中身と最後の2行を出し、通った例の文や点の行や skip の一覧は出さない。exit 1" do
    part(passing + "\nrequirement \"p は、後の仕様\" do\n  it(\"落ちるほう\") { expect(1).to eq 2 }\nend\n")
    result = run_tests(verbose: false)
    expect(result.exit_code).to eq 1
    expect(result.stdout.scan("1 failure").size).to eq 1
    expect(result.stdout).to start_with("p 4 examples, 1 failure, 1 pending\n\nFailures:\n")
    expect(result.stdout).to include("落ちるほう").and include("p_spec.rb:14").and include("expected: 2")
    expect(result.stdout).not_to include("Failed examples:")
    expect(result.stdout).not_to include("\n\n\n")
    expect(result.stdout).to include("1 parts, 4 examples, 1 failed\nfailed parts: p\n")
    expect(result.stdout).not_to include("first")
    expect(result.stdout).not_to include("Pending:")
  end

  it "例の外で起きた失敗（読み込みのエラー）も、通常で原因を出して exit 1" do
    part(passing)
    sandbox.write("harness/tools/p/broken_spec.rb", "raise \"load boom\"\n")
    result = run_tests(verbose: false)
    expect(result.exit_code).to eq 1
    expect(result.stdout).to include("load boom")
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

  it "--changed で、部品に入るファイルが無ければ何も走らせず exit 0、harness/test/ の下（run・sandbox・Gemfile）が変われば全部走らせる" do
    part(passing)
    none = run_tests("--changed", env: { "GATE_FILES" => "harness/README.md\nharness/acceptance-criteria.yml\n.gate" })
    expect(none.exit_code).to eq 0
    expect(none.stdout).to eq "changed parts: (none)\n0 parts, 0 examples, 0 failed\n"
    expect(none.stdout).not_to include("先の仕様")
    %w[test/run test/sandbox.rb test/Gemfile.lock].each do |file|
      expect(run_tests("--changed", env: { "GATE_FILES" => "harness/#{file}" }).stdout.scan("先の仕様").size).to eq(1), file
    end
  end

  it "--changed で、部品の下の部品に入るファイルはその部品を、下の部品に無いフォルダのファイルは親の部品を選ぶ" do
    part(passing)
    sandbox.write("harness/tools/p/other/other_spec.rb", "require_relative \"../../../test/spec_helper\"\n\nRSpec.part do\n  requirement(\"other は、道具の仕様\") { it(\"y\") { expect(1).to eq 1 } }\nend\n")
    sandbox.write("harness/test/own_spec.rb", "require_relative \"spec_helper\"\n\nRSpec.part do\n  requirement(\"own は、自身の仕様\") { it(\"x\") { expect(1).to eq 1 } }\nend\n")
    chosen = ->(*files) { run_tests("--changed", env: { "GATE_FILES" => files.join("\n") }).stdout[/changed parts: (.*)\n/, 1] }
    expect(chosen.("harness/tools/p/other/x.rb")).to eq "p/other"
    expect(chosen.("harness/tools/p/samples/y")).to eq "p"
    expect(chosen.("harness/README.md", "harness/tools/p/other/x.rb")).to eq "p/other"
  end

end
