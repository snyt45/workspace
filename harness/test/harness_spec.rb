require_relative "spec_helper"
require_relative "sandbox"

HARNESS = File.expand_path("..", __dir__)

RSpec.describe "harness/test/run" do
  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

  def part(body, name: "p")
    %w[run spec_helper.rb requirement_sentence.rb Gemfile Gemfile.lock].each do |file|
      sandbox.write("harness/test/#{file}", File.read(File.join(Sandbox::DOTFILES, "harness/test", file)), executable: file == "run")
    end
    write_part("tools", name, body)
  end

  def write_part(kind, name, body)
    sandbox.write("harness/#{kind}/#{name}/#{name}_spec.rb", "require_relative \"../../test/spec_helper\"\n\nRSpec.part do\n#{body}end\n")
  end

  def doctor(*args, verbose: true, chdir: sandbox.root, env: {}) = sandbox.run([sandbox.path("harness/test/run"), *(verbose ? ["--verbose"] : []), *args], chdir:, env:)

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
    result = doctor
    expect(result.exit_code).to eq(0), result.output
    expect(result.stdout).to include("tools/p\n  p は、先の仕様\n    first\n    second\n  p は、人が見る仕様\n    画面を見て決める (PENDING: 人が見るしかない)\n")
    expect(result.stdout).to include("3 examples, 0 failures, 1 pending")
  end

  it "通常は、部品ごとの件数の1行と最後の「N parts, 0 failed」だけを出す（部品が1つでも同じ）" do
    part(passing)
    one = doctor(verbose: false)
    expect(one.exit_code).to eq(0), one.output
    expect(one.stdout).to eq "p 3 examples, 0 failures, 1 pending\n1 parts, 0 failed\n"
    write_part("guardrails", "q", "  requirement(\"q は、別の仕様\") { it(\"x\") { expect(1).to eq 1 } }\n")
    two = doctor(verbose: false)
    expect(two.stdout).to eq "p 3 examples, 0 failures, 1 pending\nq 1 example, 0 failures\n2 parts, 0 failed\n"
  end

  it "通常で落ちた時は、落ちた例の名前・場所・中身と最後の2行を出し、通った例の文や点の行や skip の一覧は出さない。exit 1" do
    part(passing + "\nrequirement \"p は、後の仕様\" do\n  it(\"落ちるほう\") { expect(1).to eq 2 }\nend\n")
    result = doctor(verbose: false)
    expect(result.exit_code).to eq 1
    expect(result.stdout.scan("1 failure").size).to eq 1
    expect(result.stdout).to start_with("p 4 examples, 1 failure, 1 pending\n\nFailures:\n")
    expect(result.stdout).to include("落ちるほう").and include("p_spec.rb:14").and include("expected: 2")
    expect(result.stdout).not_to include("Failed examples:")
    expect(result.stdout).not_to include("\n\n\n")
    expect(result.stdout).to include("1 parts, 1 failed\nfailed parts: p\n")
    expect(result.stdout).not_to include("first")
    expect(result.stdout).not_to include("Pending:")
  end

  it "例の外で起きた失敗（読み込みのエラー）も、通常で原因を出して exit 1" do
    part(passing)
    sandbox.write("harness/tools/p/broken_spec.rb", "raise \"load boom\"\n")
    result = doctor(verbose: false)
    expect(result.exit_code).to eq 1
    expect(result.stdout).to include("load boom")
  end

  it "落ちる it があれば exit 1" do
    part(passing + "\nrequirement \"p は、後の仕様\" do\n  it(\"落ちるほう\") { expect(1).to eq 2 }\nend\n")
    result = doctor
    expect(result.exit_code).to eq 1
    expect(result.stdout).to include("落ちるほう (FAILED - 1)")
  end

  it "skills・tools・guardrails のどのフォルダの部品も、見出しにフォルダごと出して走らせる" do
    part(passing)
    write_part("guardrails", "q", "  requirement(\"q は、別の仕様\") { it(\"x\") { expect(1).to eq 1 } }\n")
    result = doctor
    expect(result.exit_code).to eq(0), result.output
    expect(result.stdout).to include("tools/p\n").and include("guardrails/q\n")
  end

  it "部品を並べて走らせても、出力は部品の順に混ざらず、落ちた部品の名前を最後に並べて exit 1" do
    part(passing.gsub("p は", "a は"), name: "a")
    write_part("tools", "b", "  requirement(\"b は、落ちる仕様\") { it(\"b の it\") { expect(1).to eq 2 } }\n")
    write_part("guardrails", "c", "  requirement(\"c は、通る仕様\") { it(\"c の it\") { expect(1).to eq 1 } }\n")
    write_part("skills", "d", "  requirement(\"d は、落ちる仕様\") { it(\"d の it\") { expect(1).to eq 2 } }\n")
    result = doctor
    expect(result.exit_code).to eq 1
    headings = result.stdout.lines.grep(%r{\A(skills|tools|guardrails)/}).map(&:strip)
    expect(headings).to eq %w[skills/d tools/a tools/b guardrails/c]
    expect(result.stdout.lines.last(2).map(&:strip)).to eq ["4 parts, 2 failed", "failed parts: d b"]
  end

  it "harness 直下の *_spec.rb も、部品のあとに、ファイル名の見出しで走らせる" do
    part(passing)
    sandbox.write("harness/test/own_spec.rb", "require_relative \"spec_helper\"\n\nRSpec.part do\n  requirement(\"own は、自身の仕様\") { it(\"x\") { expect(1).to eq 1 } }\nend\n")
    result = doctor
    expect(result.exit_code).to eq(0), result.output
    expect(result.stdout.lines.grep(/\A(tools\/|own)/).map(&:strip)).to eq %w[tools/p own]
  end

  it "部品の中の道具のフォルダ（spec.md と *_spec.rb）も、部品/道具 の名前の1部品として走らせる" do
    spec_md_part("# sub\n\n## sub は、あいさつする\n\n```console\n$ echo hello\nhello\n```\n")
    sandbox.write("harness/tools/p/sub/spec.md", File.read(sandbox.path("harness/tools/s/spec.md")))
    sandbox.write("harness/tools/p/sub/starting_state.rb", File.read(sandbox.path("harness/tools/s/starting_state.rb")))
    sandbox.write("harness/tools/p/other/other_spec.rb", "require_relative \"../../../test/spec_helper\"\n\nRSpec.part do\n  requirement(\"other は、道具の仕様\") { it(\"y\") { expect(1).to eq 1 } }\nend\n")
    result = doctor
    expect(result.exit_code).to eq(0), result.output
    expect(result.stdout.lines.grep(%r{\Atools/}).map(&:strip)).to eq %w[tools/p tools/p/other tools/p/sub tools/s]
    other = doctor("p/other").stdout
    expect(other).to include("道具の仕様")
    expect(other).not_to include("あいさつする")
  end

  it "部品の名前をつけると、その部品だけ走らせる" do
    part(passing)
    write_part("guardrails", "q", "  requirement(\"q は、別の仕様\") { it(\"x\") { expect(1).to eq 1 } }\n")
    expect(doctor("q").stdout).not_to include("先の仕様")
    expect(doctor("q").stdout).to include("別の仕様")
  end

  it "--changed を付けると、GATE_FILES の変わったファイルが入る部品だけ走らせ、部品に入らないファイルは無視する" do
    part(passing)
    write_part("guardrails", "q", "  requirement(\"q は、別の仕様\") { it(\"x\") { expect(1).to eq 1 } }\n")
    result = doctor("--changed", env: { "GATE_FILES" => "harness/guardrails/q/other.rb\nharness/README.md\nlib/x.rb" })
    expect(result.exit_code).to eq(0), result.output
    expect(result.stdout).to include("changed parts: q\n").and include("別の仕様")
    expect(result.stdout).not_to include("先の仕様")
  end

  it "--changed で、部品に入るファイルが無ければ何も走らせず exit 0、harness/test/ の下が変われば全部走らせる" do
    part(passing)
    none = doctor("--changed", env: { "GATE_FILES" => "harness/README.md\nharness/acceptance-criteria.yml\n.gate" })
    expect(none.exit_code).to eq 0
    expect(none.stdout).to include("changed parts: (none)")
    expect(none.stdout).not_to include("先の仕様")
    all = doctor("--changed", env: { "GATE_FILES" => "harness/test/spec_helper.rb" })
    expect(all.stdout).to include("先の仕様")
  end

  it "--changed で、部品の下の部品に入るファイルはその部品を、下の部品に無いフォルダのファイルは親の部品を、harness 直下の *_spec.rb はそのファイルを選ぶ" do
    part(passing)
    sandbox.write("harness/tools/p/other/other_spec.rb", "require_relative \"../../../test/spec_helper\"\n\nRSpec.part do\n  requirement(\"other は、道具の仕様\") { it(\"y\") { expect(1).to eq 1 } }\nend\n")
    sandbox.write("harness/test/own_spec.rb", "require_relative \"spec_helper\"\n\nRSpec.part do\n  requirement(\"own は、自身の仕様\") { it(\"x\") { expect(1).to eq 1 } }\nend\n")
    chosen = ->(*files) { doctor("--changed", env: { "GATE_FILES" => files.join("\n") }).stdout[/changed parts: (.*)\n/, 1] }
    expect(chosen.("harness/tools/p/other/x.rb")).to eq "p/other"
    expect(chosen.("harness/tools/p/samples/y", "harness/tools/p/spec.md")).to eq "p"
    expect(chosen.("harness/own_spec.rb", "harness/tools/p/other/x.rb")).to eq "own_spec.rb p/other"
  end

  it "--changed で、harness/test/ の下（run・sandbox・spec_md・Gemfile）が変われば、全部の部品を走らせる" do
    part(passing)
    %w[test/run test/spec_md/spec_md_world.rb test/sandbox.rb test/Gemfile.lock].each do |file|
      expect(doctor("--changed", env: { "GATE_FILES" => "harness/#{file}" }).stdout.scan("先の仕様").size).to eq(1), file
    end
  end

  it "--changed で、GATE_FILES に引用符つきの行があれば、部品を黙って捨てず、理由を出して失敗する" do
    part(passing)
    result = doctor("--changed", env: { "GATE_FILES" => "\"harness/tools/p/\\343.rb\"" })
    expect(result.exit_code).not_to eq 0
    expect(result.output).to include("quoted")
    outside = doctor("--changed", env: { "GATE_FILES" => "\"docs/\\343.md\"\nharness/tools/p/x.rb" })
    expect(outside.exit_code).to eq 0
  end

  it "--changed に GATE_FILES が無ければ、理由を出して失敗する" do
    part(passing)
    result = doctor("--changed", env: { "GATE_FILES" => "" })
    expect(result.exit_code).not_to eq 0
    expect(result.output).to include("GATE_FILES")
  end

  it "無い部品の名前をつけると、失敗で分かる" do
    part(passing)
    result = doctor("nothing")
    expect(result.exit_code).not_to eq 0
    expect(result.output).to include("nothing")
  end

  it "どのフォルダから打っても動く" do
    part(passing)
    expect(doctor(chdir: "/").exit_code).to eq 0
  end

  it "it が1つも無い requirement があれば、その文を出して exit 1" do
    part("  requirement(\"p は、空の仕様\") { }\n  requirement(\"p は、仕様\") { it(\"中\") { expect(1).to eq 1 } }\n")
    result = doctor
    expect(result.exit_code).to eq 1
    expect(result.output).to include("requirement without any it: p は、空の仕様 (./harness/tools/p/p_spec.rb:4)")
  end

  it "requirement の外に it があれば、その文を出して exit 1" do
    part("  it(\"外の it\") { expect(1).to eq 1 }\n  requirement(\"p は、仕様\") { it(\"中\") { expect(1).to eq 1 } }\n")
    result = doctor
    expect(result.exit_code).to eq 1
    expect(result.output).to include("it outside a requirement: tools/p 外の it (./harness/tools/p/p_spec.rb:4)")
  end

  def spec_md_part(text)
    part(passing)
    %w[spec_md.rb spec_md_spec.rb spec_md_world.rb].each { sandbox.write("harness/test/spec_md/#{it}", File.read(File.join(Sandbox::DOTFILES, "harness/test/spec_md", it))) }
    sandbox.write("harness/test/sandbox.rb", File.read(File.join(Sandbox::DOTFILES, "harness/test/sandbox.rb")))
    sandbox.write("harness/tools/s/spec.md", text)
    sandbox.write("harness/tools/s/starting_state.rb", <<~RUBY)
      class StartingState < SpecMdWorld
        def initialize(_state) = super()
      end
    RUBY
  end

  it "spec.md の例を実行し、画面が違えば spec.md との差分を - と + で出して exit 1" do
    spec_md_part("# s\n\n## s は、あいさつする\n\n```console\n$ echo hello\nhello\n$ echo bye\nbye bye\n```\n")
    result = doctor("s")
    expect(result.exit_code).to eq 1
    shown = result.output.lines.map(&:strip)
    expect(shown).to include("spec.md:6 の例と、実際の画面が違う（- が spec.md、+ が実際）", "$ echo bye", "- bye bye", "+ bye")
    expect(shown).not_to include("- hello")
  end

  it "spec.md の hook の例で、止まるか通るかが違えば、差分を出して exit 1" do
    spec_md_part("# s\n\n## s は、止める\n\n```hook\n止まる  ls\n通る    ls\n```\n")
    sandbox.write("harness/tools/s/starting_state.rb", <<~RUBY)
      class StartingState < SpecMdWorld
        def initialize(_state) = super()
        def judge(_command) = ["止まる", ""]
      end
    RUBY
    shown = doctor("s").output.lines.map(&:strip)
    expect(shown).to include("- 通る    ls", "+ 止まる  ls")
  end

  it "spec.md で失敗した例の理由が標準出力に出ていれば、exit 1" do
    spec_md_part("# s\n\n## s は、失敗する\n\n```console\n$ echo reason; exit 1\nreason\n(exit 1)\n```\n")
    result = doctor("s")
    expect(result.exit_code).to eq 1
    expect(result.output).to include("標準出力に出ている")
  end

  it "spec.md の規則の文が決まりを破れば、行番号と理由を出して exit 1" do
    long = "あ" * 81
    spec_md_part("# s\n\n## 主語が無い\n\n```console\n$ true\n```\n\n## s は、その動きをする\n\n## s は、#{long}\n\n説明の文\n")
    result = doctor("s")
    expect(result.exit_code).to eq 1
    expect(result.output.lines.map(&:strip)).to include("3: 主語「s は」が無い: 主語が無い", "9: 例が無い: s は、その動きをする", "9: 指す言葉「その」: s は、その動きをする",
                                                         "11: 85字（80字まで）: s は、#{long}", "13: 規則と例のほかの文: 説明の文")
  end

  it "it が1つも無ければ、exit 1" do
    part("  requirement(\"p は、空の仕様\") { }\n")
    expect(doctor.exit_code).to eq 1
  end
end

RSpec.part do
  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

  unlinked = %w[tools/review]
  tools = Dir[File.join(HARNESS, "{tools,skills}", "{*,*/*}")].select { File.executable?(File.join(it, File.basename(it))) }.map { it.delete_prefix("#{HARNESS}/") }

  requirement "どの tool も、harness は、-h と --help で使い方を出して成功で終わり、bin/bin のリンク越しでも同じに動く" do
    tools.sort.each do |tool|
      name = File.basename(tool)
      it tool do
        executable = File.join(Sandbox::DOTFILES, "harness", tool, name)
        link = File.join(Sandbox::DOTFILES, "bin/bin", name)
        expect(File.readlink(link)).to eq "../../harness/#{tool}/#{name}" unless unlinked.include?(tool)

        [executable, *(link unless unlinked.include?(tool))].product(%w[-h --help]).each do |command, option|
          result = sandbox.run([command, option])
          expect(result.exit_code).to eq(0), "#{command} #{option}: #{result.output}"
          expect(result.stdout).to start_with("#{name} - "), "#{command} #{option}: #{result.output}"
        end
      end
    end
  end
end
