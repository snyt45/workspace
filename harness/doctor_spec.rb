require_relative "spec_helper"
require_relative "../test/support/sandbox"

RSpec.describe "harness/doctor" do
  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

  def part(body, name: "p")
    %w[doctor spec_helper.rb Gemfile Gemfile.lock].each do |file|
      sandbox.write("harness/#{file}", File.read(File.join(Sandbox::DOTFILES, "harness", file)), executable: file == "doctor")
    end
    write_part("tools", name, body)
  end

  def write_part(kind, name, body)
    sandbox.write("harness/#{kind}/#{name}/#{name}_spec.rb", "require_relative \"../../spec_helper\"\n\nRSpec.part do\n#{body}end\n")
  end

  def doctor(*args, chdir: sandbox.root) = sandbox.run([sandbox.path("harness/doctor"), *args], chdir:)

  let(:passing) do
    <<~RUBY
      requirement "先の仕様" do
        it("first") { expect(1).to eq 1 }
        it("second") { expect(2).to eq 2 }
      end

      requirement "人が見る仕様" do
        it("画面を見て決める", skip: "人が見るしかない") { }
      end
    RUBY
  end

  it "仕様ごとに it の文を出し、通れば exit 0。人が見る仕様は skip の理由つきで通す" do
    part(passing)
    result = doctor
    expect(result.exit_code).to eq(0), result.output
    expect(result.stdout).to include("tools/p\n  先の仕様\n    first\n    second\n  人が見る仕様\n    画面を見て決める (PENDING: 人が見るしかない)\n")
    expect(result.stdout).to include("3 examples, 0 failures, 1 pending")
  end

  it "落ちる it があれば exit 1" do
    part(passing + "\nrequirement \"後の仕様\" do\n  it(\"落ちるほう\") { expect(1).to eq 2 }\nend\n")
    result = doctor
    expect(result.exit_code).to eq 1
    expect(result.stdout).to include("落ちるほう (FAILED - 1)")
  end

  it "skills・tools・guardrails のどのフォルダの部品も、見出しにフォルダごと出して走らせる" do
    part(passing)
    write_part("guardrails", "q", "  requirement(\"別の仕様\") { it(\"x\") { expect(1).to eq 1 } }\n")
    result = doctor
    expect(result.exit_code).to eq(0), result.output
    expect(result.stdout).to include("tools/p\n").and include("guardrails/q\n")
  end

  it "部品を並べて走らせても、出力は部品の順に混ざらず、落ちた部品の名前を最後に並べて exit 1" do
    part(passing, name: "a")
    write_part("tools", "b", "  requirement(\"落ちる仕様\") { it(\"b の it\") { expect(1).to eq 2 } }\n")
    write_part("guardrails", "c", "  requirement(\"通る仕様\") { it(\"c の it\") { expect(1).to eq 1 } }\n")
    write_part("skills", "d", "  requirement(\"落ちる仕様\") { it(\"d の it\") { expect(1).to eq 2 } }\n")
    result = doctor
    expect(result.exit_code).to eq 1
    headings = result.stdout.lines.grep(%r{\A(skills|tools|guardrails)/}).map(&:strip)
    expect(headings).to eq %w[skills/d tools/a tools/b guardrails/c]
    expect(result.stdout.lines.last(2).map(&:strip)).to eq ["4 部品、落ちた部品 2", "落ちた部品: d b"]
  end

  it "harness 直下の *_spec.rb も、部品のあとに、ファイル名の見出しで走らせる" do
    part(passing)
    sandbox.write("harness/own_spec.rb", "require_relative \"spec_helper\"\n\nRSpec.part do\n  requirement(\"自身の仕様\") { it(\"x\") { expect(1).to eq 1 } }\nend\n")
    result = doctor
    expect(result.exit_code).to eq(0), result.output
    expect(result.stdout.lines.grep(/\A(tools\/|own)/).map(&:strip)).to eq %w[tools/p own]
  end

  it "部品の中の道具のフォルダ（spec.md と *_spec.rb）も、部品/道具 の名前の1部品として走らせる" do
    spec_md_part("# sub\n\n## sub は、あいさつする\n\n```console\n$ echo hello\nhello\n```\n")
    sandbox.write("harness/tools/p/sub/spec.md", File.read(sandbox.path("harness/tools/s/spec.md")))
    sandbox.write("harness/tools/p/sub/starting_state.rb", File.read(sandbox.path("harness/tools/s/starting_state.rb")))
    sandbox.write("harness/tools/p/other/other_spec.rb", "require_relative \"../../../spec_helper\"\n\nRSpec.part do\n  requirement(\"道具の仕様\") { it(\"y\") { expect(1).to eq 1 } }\nend\n")
    result = doctor
    expect(result.exit_code).to eq(0), result.output
    expect(result.stdout.lines.grep(%r{\Atools/}).map(&:strip)).to eq %w[tools/p tools/p/other tools/p/sub tools/s]
    other = doctor("p/other").stdout
    expect(other).to include("道具の仕様")
    expect(other).not_to include("あいさつする")
  end

  it "部品の名前をつけると、その部品だけ走らせる" do
    part(passing)
    write_part("guardrails", "q", "  requirement(\"別の仕様\") { it(\"x\") { expect(1).to eq 1 } }\n")
    expect(doctor("q").stdout).not_to include("先の仕様")
    expect(doctor("q").stdout).to include("別の仕様")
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
    part("  requirement(\"空の仕様\") { }\n  requirement(\"仕様\") { it(\"中\") { expect(1).to eq 1 } }\n")
    result = doctor
    expect(result.exit_code).to eq 1
    expect(result.output).to include("it が1つも無い requirement: 空の仕様 (./harness/tools/p/p_spec.rb:4)")
  end

  it "requirement の外に it があれば、その文を出して exit 1" do
    part("  it(\"外の it\") { expect(1).to eq 1 }\n  requirement(\"仕様\") { it(\"中\") { expect(1).to eq 1 } }\n")
    result = doctor
    expect(result.exit_code).to eq 1
    expect(result.output).to include("requirement の外の it: tools/p 外の it (./harness/tools/p/p_spec.rb:4)")
  end

  def spec_md_part(text)
    part(passing)
    %w[spec_md.rb spec_md_spec.rb spec_md_world.rb].each { sandbox.write("harness/#{it}", File.read(File.join(Sandbox::DOTFILES, "harness", it))) }
    sandbox.write("test/support/sandbox.rb", File.read(File.join(Sandbox::DOTFILES, "test/support/sandbox.rb")))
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
    part("  requirement(\"空の仕様\") { }\n")
    expect(doctor.exit_code).to eq 1
  end
end
