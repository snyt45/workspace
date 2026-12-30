require "json"
require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"

RSpec.part do
  WRITE_DOC = File.join(Sandbox::DOTFILES, "harness/skills/write-doc")
  WORKFLOWS = File.join(WRITE_DOC, "workflows")
  LINT_LINE = "draft.md:3: 前置きと締めの決まり文句「結論から言うと」: 消して、用件から書く" # workflow_runner.mjs が返す値

  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

  def workflow(scenario, file = "write-doc.js")
    run = sandbox.run(["node", File.join(WRITE_DOC, "workflow_runner.mjs"), File.join(WORKFLOWS, file), scenario])
    raise run.stderr unless run.success?
    run.json
  end

  def prompt_file(name) = File.read(File.join(WRITE_DOC, "prompts", "#{name}.md"), encoding: "UTF-8")

  requirement "write-doc は、Markdown の文書を返す前に、直す役へ --type 付きで lint.rb を打たせる" do
    it "直す役の指示に lint のコマンドと直し方があり、型の名前を渡す" do
      expect(prompt_file("polish-document")).to include("lint.rb --type <型の名前>", "見つかった所を直し")
      expect(workflow("document").dig("prompts", "polish-document")).to include("- 型の名前: agenda")
    end
  end

  requirement "write-doc は、直した後も残った lint.rb の指摘を、返り値の lint に入れる" do
    it "残った出力をそのまま lint にし、指摘が無ければ空にする" do
      expect(workflow("document_lint_left").dig("result", "lint")).to eq LINT_LINE
      expect(workflow("document").dig("result", "lint")).to eq ""
      expect(workflow("document").dig("schemas", "polish-document", "required")).to include("lint_stdout")
    end
  end

  requirement "write-doc は、呼ぶ側が渡したリポジトリの場所を、直す役の lint.rb まで渡す" do
    it "write-doc に repo を渡した時と pr の時に、直す役の値へ場所が入る" do
      expect(workflow("document_with_repo").dig("prompts", "polish-document")).to include("- リポジトリの場所: /r/repo")
      expect(workflow("pr", "pr.js").dig("prompts", "polish-document")).to include("- リポジトリの場所: /r/repo")
      expect(workflow("document").dig("prompts", "polish-document")).not_to include("リポジトリの場所")
    end
  end
end
