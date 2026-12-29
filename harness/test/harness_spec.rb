require_relative "spec_helper"
require_relative "sandbox"

HARNESS = File.expand_path("..", __dir__)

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

  it "仕様ごとに it の文を出し、通れば exit 0。人が見る仕様は skip の理由つきで通す" do
    part(passing)
    result = run_tests
    expect(result.exit_code).to eq(0), result.output
    expect(result.stdout).to include("tools/p\n  p は、先の仕様\n    first\n    second\n  p は、人が見る仕様\n    画面を見て決める (PENDING: 人が見るしかない)\n")
    expect(result.stdout).to include("3 examples, 0 failures, 1 pending")
  end

  it "通常は、部品ごとの件数の1行と最後の「N parts, M examples, 0 failed」だけを出す（部品が1つでも同じ）" do
    part(passing)
    one = run_tests(verbose: false)
    expect(one.exit_code).to eq(0), one.output
    expect(one.stdout).to eq "p 3 examples, 0 failures, 1 pending\n1 parts, 3 examples, 0 failed\n"
    write_part("guardrails", "q", "  requirement(\"q は、別の仕様\") { it(\"x\") { expect(1).to eq 1 } }\n")
    two = run_tests(verbose: false)
    expect(two.stdout).to eq "p 3 examples, 0 failures, 1 pending\nq 1 example, 0 failures\n2 parts, 4 examples, 0 failed\n"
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

  it "部品を並べて走らせても、出力は部品の順に混ざらず、落ちた部品の名前を最後に並べて exit 1" do
    part(passing.gsub("p は", "a は"), name: "a")
    write_part("tools", "b", "  requirement(\"b は、落ちる仕様\") { it(\"b の it\") { expect(1).to eq 2 } }\n")
    write_part("guardrails", "c", "  requirement(\"c は、通る仕様\") { it(\"c の it\") { expect(1).to eq 1 } }\n")
    write_part("skills", "d", "  requirement(\"d は、落ちる仕様\") { it(\"d の it\") { expect(1).to eq 2 } }\n")
    result = run_tests
    expect(result.exit_code).to eq 1
    headings = result.stdout.lines.grep(%r{\A(skills|tools|guardrails)/}).map(&:strip)
    expect(headings).to eq %w[skills/d tools/a tools/b guardrails/c]
    expect(result.stdout.lines.last(2).map(&:strip)).to eq ["4 parts, 6 examples, 2 failed", "failed parts: d b"]
  end

  it "harness/test の下の *_spec.rb も、部品のあとに、ファイル名の見出しで走らせる" do
    part(passing)
    sandbox.write("harness/test/own_spec.rb", "require_relative \"spec_helper\"\n\nRSpec.part do\n  requirement(\"own は、自身の仕様\") { it(\"x\") { expect(1).to eq 1 } }\nend\n")
    result = run_tests
    expect(result.exit_code).to eq(0), result.output
    expect(result.stdout.lines.grep(/\A(tools\/|own)/).map(&:strip)).to eq %w[tools/p own]
  end

  it "部品の中の道具のフォルダ（*_spec.rb）も、部品/道具 の名前の1部品として走らせる" do
    part(passing)
    sandbox.write("harness/tools/p/sub/sub_spec.rb", "require_relative \"../../../test/spec_helper\"\n\nRSpec.part do\n  requirement(\"sub は、道具の仕様\") { it(\"y\") { expect(1).to eq 1 } }\nend\n")
    result = run_tests
    expect(result.exit_code).to eq(0), result.output
    expect(result.stdout.lines.grep(%r{\Atools/}).map(&:strip)).to eq %w[tools/p tools/p/sub]
    sub = run_tests("p/sub").stdout
    expect(sub).to include("道具の仕様")
    expect(sub).not_to include("先の仕様")
  end

  def numbered(range, name: "p", failing: nil)
    examples = range.map { "  it(\"例#{it}\") { File.write(#{sandbox.path('ran').inspect}, \"#{it}\\n\", mode: \"a\"); expect(#{it == failing}).to eq false }\n" }
    "requirement \"#{name} は、多い仕様\" do\n#{examples.join}end\n"
  end

  def numbers_ran = sandbox.read("ran").lines.map(&:to_i).sort

  it "例の多い部品は組に分けて流し、例を1回ずつ流して、足した件数を部品の1行に部品の順で出す" do
    part(numbered(1..40, name: "a"), name: "a")
    write_part("tools", "b", "  requirement(\"b は、仕様\") { it(\"x\") { expect(1).to eq 1 } }\n")
    result = run_tests(verbose: false)
    expect(result.exit_code).to eq(0), result.output
    expect(result.stdout).to eq "a 40 examples, 0 failures\nb 1 example, 0 failures\n2 parts, 41 examples, 0 failed\n"
    expect(numbers_ran).to eq (1..40).to_a
    ran = run_tests("a").stdout
    expect((1..40).count { ran.include?("例#{it}\n") }).to eq 40
  end

  it "組の1つで例が落ちると、落ちた例の名前・場所・中身を出し、部品を1回だけ数えて exit 1" do
    part(numbered(1..40, failing: 23))
    result = run_tests(verbose: false)
    expect(result.exit_code).to eq 1
    expect(result.stdout).to start_with("p 40 examples, 1 failure\n\nFailures:\n")
    expect(result.stdout).to include("多い仕様 例23").and include("p_spec.rb:27").and include("expected: false")
    expect(result.stdout).to end_with("1 parts, 40 examples, 1 failed\nfailed parts: p\n")
    expect(numbers_ran).to eq (1..40).to_a
  end

  it "組に分けた部品の読み込みのエラーは、原因を1回だけ出して exit 1" do
    part(numbered(1..40))
    sandbox.write("harness/tools/p/broken_spec.rb", "raise \"load boom\"\n")
    result = run_tests(verbose: false)
    expect(result.exit_code).to eq 1
    expect(result.stdout.scan("RuntimeError").size).to eq(1), result.stdout
    expect(result.stdout).to include("load boom").and include("1 error occurred outside of examples")
    expect(result.stdout).to end_with("1 parts, 0 examples, 1 failed\nfailed parts: p\n")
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

  it "--changed で、GATE_FILES に引用符つきの行があれば、部品を黙って捨てず、理由を出して失敗する" do
    part(passing)
    result = run_tests("--changed", env: { "GATE_FILES" => "\"harness/tools/p/\\343.rb\"" })
    expect(result.exit_code).not_to eq 0
    expect(result.output).to include("quoted")
    outside = run_tests("--changed", env: { "GATE_FILES" => "\"docs/\\343.md\"\nharness/tools/p/x.rb" })
    expect(outside.exit_code).to eq 0
  end

  it "--changed に GATE_FILES が無ければ、理由を出して失敗する" do
    part(passing)
    result = run_tests("--changed", env: { "GATE_FILES" => "" })
    expect(result.exit_code).not_to eq 0
    expect(result.output).to include("GATE_FILES")
  end

  it "無い部品の名前をつけると、失敗で分かる" do
    part(passing)
    result = run_tests("nothing")
    expect(result.exit_code).not_to eq 0
    expect(result.output).to include("nothing")
  end

  it "LANG と LC_* が無くても、日本語の spec を持つ部品を流せる" do
    part(passing)
    result = run_tests(env: Sandbox::NO_LOCALE)
    expect(result.exit_code).to eq(0), result.output
  end

  it "どのフォルダから打っても動く" do
    part(passing)
    expect(run_tests(chdir: "/").exit_code).to eq 0
  end

  it "it が1つも無い requirement があれば、その文を出して exit 1" do
    part("  requirement(\"p は、空の仕様\") { }\n  requirement(\"p は、仕様\") { it(\"中\") { expect(1).to eq 1 } }\n")
    result = run_tests
    expect(result.exit_code).to eq 1
    expect(result.output).to include("requirement without any it: p は、空の仕様 (./harness/tools/p/p_spec.rb:4)")
  end

  it "requirement の外に it があれば、その文を出して exit 1" do
    part("  it(\"外の it\") { expect(1).to eq 1 }\n  requirement(\"p は、仕様\") { it(\"中\") { expect(1).to eq 1 } }\n")
    result = run_tests
    expect(result.exit_code).to eq 1
    expect(result.output).to include("it outside a requirement: tools/p 外の it (./harness/tools/p/p_spec.rb:4)")
  end

end

RSpec.part do
  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

  tools = Dir[File.join(HARNESS, "{tools,skills}", "{*,*/*}")].select { File.executable?(File.join(it, File.basename(it))) }.map { it.delete_prefix("#{HARNESS}/") }

  requirement "どの tool も、harness は、-h と --help で使い方を出して成功で終わり、bin/bin のリンク越しでも同じに動く" do
    tools.sort.each do |tool|
      name = File.basename(tool)
      it tool do
        executable = File.join(Sandbox::DOTFILES, "harness", tool, name)
        link = File.join(Sandbox::DOTFILES, "bin/bin", name)
        expect(File.readlink(link)).to eq "../../harness/#{tool}/#{name}"

        [executable, link].product(%w[-h --help]).each do |command, option|
          result = sandbox.run([command, option])
          expect(result.exit_code).to eq(0), "#{command} #{option}: #{result.output}"
          expect(result.stdout).to start_with("#{name} - "), "#{command} #{option}: #{result.output}"
        end
      end
    end
  end
end

