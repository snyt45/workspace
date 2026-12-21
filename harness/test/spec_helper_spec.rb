require_relative "spec_helper"
require_relative "sandbox"

RSpec.part do
  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

  def run_with(sentence, name: "p", inside_part: true)
    %w[run spec_helper.rb requirement_sentence.rb Gemfile Gemfile.lock].each do |file|
      sandbox.write("harness/test/#{file}", File.read(File.join(Sandbox::DOTFILES, "harness/test", file)), executable: file == "run")
    end
    body = "  requirement(#{sentence.inspect}) { it(\"x\") { expect(1).to eq 1 } }\n"
    group = inside_part ? "RSpec.part" : "RSpec.describe \"x\""
    sandbox.write("harness/tools/#{name}/#{name}_spec.rb", "require_relative \"../../test/spec_helper\"\n\n#{group} do\n#{body}end\n")
    sandbox.run([sandbox.path("harness/test/run")], chdir: sandbox.root)
  end

  requirement "主語「<部品> は」を含む80字までの文なら、spec_helper は、requirement を通す" do
    it "確かめる" do
      result = run_with("p は、動く")
      expect(result.exit_code).to eq(0), result.output
    end
  end

  requirement "主語「<部品> は」が無い文は、spec_helper は、部品と文と理由を出して失敗にする" do
    it "確かめる" do
      result = run_with("動く")
      expect(result.exit_code).to eq 1
      expect(result.output).to include("requirement wording: p: 主語「p は」が無い: 動く")
    end
  end

  requirement "80字を超える文は、spec_helper は、字数を出して失敗にする" do
    it "確かめる" do
      sentence = "p は、#{'長い' * 40}"
      result = run_with(sentence)
      expect(result.exit_code).to eq 1
      expect(result.output).to include("requirement wording: p: #{sentence.size}字（80字まで）: #{sentence}")
    end
  end

  requirement "指す言葉を含む文は、spec_helper は、見つけた言葉を出して失敗にする" do
    it "確かめる" do
      result = run_with("p は、これを動かす")
      expect(result.exit_code).to eq 1
      expect(result.output).to include("requirement wording: p: 指す言葉「これ」: p は、これを動かす")
    end
  end

  requirement "RSpec.part の外にある requirement は、spec_helper は、文と場所を出して失敗にする" do
    it "確かめる" do
      result = run_with("p は、動く", inside_part: false)
      expect(result.exit_code).to eq 1
      expect(result.output).to include("requirement outside RSpec.part: p は、動く (./harness/tools/p/p_spec.rb:4)")
    end
  end
end
