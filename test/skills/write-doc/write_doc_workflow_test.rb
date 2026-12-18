require "minitest/autorun"
require "json"
require "open3"

WORKFLOWS_DIR = File.expand_path("../../../harness/skills/write-doc/workflows", __dir__)
PROMPTS_DIR = File.expand_path("../../../harness/skills/write-doc/prompts", __dir__)

def run_workflow(file, scenario)
  out, err, status = Open3.capture3("node", File.join(__dir__, "workflow_runner.mjs"), File.join(WORKFLOWS_DIR, file), scenario)
  raise err unless status.success?
  JSON.parse(out)
end

def write_doc(scenario) = run_workflow("write-doc.js", scenario)

describe "write-doc の workflow" do
  page_url = "https://example.test/artifact/abc"

  describe "type research" do
    it "流れは、書く、初見レビュー、直すの順で進む" do
      assert_equal ["Draft", "Fresh Eyes", "Polish"], write_doc("readable")["phases"]
    end

    it "初見レビューの読み手と、言葉の読み手と、直し役に、ページの URL を渡す" do
      prompts = write_doc("readable")["prompts"]

      %w[fresh-eyes-page review-words polish-page].each do |role|
        assert_includes prompts[role], "url: #{page_url}"
      end
    end

    it "読み手がページを読めた時は、読めなかった印を付けない" do
      assert_equal false, write_doc("readable").dig("result", "fresh_eyes_failed")
    end

    it "読み手がページを読めなかった時は、返り値にそう書き、直し役に指摘は無いと渡す" do
      result = write_doc("unreadable")

      assert_equal true, result.dig("result", "fresh_eyes_failed")
      assert_includes result.dig("prompts", "polish-page"), "読めなかった"
      refute_includes result.dig("prompts", "polish-page"), "止まった所:\n- 無し"
    end

    it "言葉の読み手の指摘が、返り値の fresh_eyes に入り、直し役に渡る" do
      result = write_doc("readable")

      assert_equal ["word"], result.dig("result", "fresh_eyes", "stops").map { |stop| stop["kind"] }
      assert_includes result.dig("prompts", "polish-page"), "[word]「指紋」"
    end

    it "言葉の読み手だけが読めなかった時、今の読み手の指摘は残して直し役に渡し、読めなかった扱いにもする" do
      result = write_doc("only_words_failed")

      assert_equal true, result.dig("result", "fresh_eyes_failed")
      assert_equal ["stop"], result.dig("result", "fresh_eyes", "stops").map { |stop| stop["kind"] }
      assert_includes result.dig("prompts", "polish-page"), "[stop]「止まった所」"
    end

    it "今の読み手だけが読めなかった時、言葉の指摘は残して直し役に渡し、読めなかった扱いにもする" do
      result = write_doc("only_read_failed")

      assert_equal true, result.dig("result", "fresh_eyes_failed")
      assert_equal ["word"], result.dig("result", "fresh_eyes", "stops").map { |stop| stop["kind"] }
      assert_includes result.dig("prompts", "polish-page"), "[word]「指紋」"
    end

    it "読み手が失敗して null で返っても、読めなかった扱いにして最後まで進む" do
      %w[null_stops null_words].each do |scenario|
        result = write_doc(scenario)

        assert_equal true, result.dig("result", "fresh_eyes_failed"), scenario
        assert_equal "https://example.test/artifact/abc", result.dig("result", "url"), scenario
      end
    end
  end

  describe "骨組みから書く側" do
    it "流れは、事実を集め、書き、初見レビューし、直す順で進む" do
      assert_equal ["Gather", "Draft", "Fresh Eyes", "Polish"], write_doc("document")["phases"]
    end

    it "事実を渡した節は、集めない" do
      assert_nil write_doc("document_with_facts")["prompts"]["gather-facts"]
      refute_nil write_doc("document")["prompts"]["gather-facts"]
    end

    it "初見レビューの指摘と言葉の指摘が、直し役に渡る" do
      result = write_doc("document")

      assert_includes result.dig("prompts", "polish-document"), "[stop]「止まった所」"
      assert_includes result.dig("prompts", "polish-document"), "[word]「指紋」"
      assert_equal ["stop", "word"], result.dig("result", "fresh_eyes", "stops").map { |stop| stop["kind"] }
    end

    it "読み手が失敗して null で返っても、読めなかった扱いにして最後まで進む" do
      %w[document_null_stops document_null_words].each do |scenario|
        result = write_doc(scenario)

        assert_equal true, result.dig("result", "fresh_eyes_failed"), scenario
        assert_equal "# 直した", result.dig("result", "markdown"), scenario
      end
    end
  end

  describe "pr" do
    it "write-doc に説明を書かせ、その後に1枚にして、パスを返す" do
      result = run_workflow("pr.js", "pr")

      assert_equal ["Write Doc", "Gather", "Draft", "Fresh Eyes", "Polish", "One Pager"], result["phases"]
      assert_equal "/tmp/one.md", result.dig("result", "onePage")
      assert_includes result.dig("prompts", "writeOnePager"), "# 直した"
      assert_includes result.dig("prompts", "writeOnePager"), "/tmp/pr-repo.md"
    end
  end

  describe "指示文" do
    it "workflow が読ませる prompts のファイルは、全部ある" do
      sources = Dir[File.join(WORKFLOWS_DIR, "*.js")].map { |file| File.read(file) }
      names = sources.flat_map { |source| source.scan(/\bask\('([a-z-]+)'/) + source.scan(%r{prompts/([a-z-]+)\.md}) }.flatten.uniq

      refute_empty names
      names.each { |name| assert File.exist?(File.join(PROMPTS_DIR, "#{name}.md")), name }
    end

    it "prompts の md が指すほかの md も、全部ある" do
      Dir[File.join(PROMPTS_DIR, "*.md")].each do |file|
        File.read(file).scan(%r{write-doc/prompts/([a-z-]+)\.md}).flatten.each do |name|
          assert File.exist?(File.join(PROMPTS_DIR, "#{name}.md")), "#{File.basename(file)} → #{name}"
        end
      end
    end

    it "書き役と直し役は、文章の決まりを読ませる md を読み、その md が writing-rules と nihongo の技術文書の決まりを指す" do
      %w[draft-page polish-page draft-document polish-document].each do |role|
        assert_includes File.read(File.join(PROMPTS_DIR, "#{role}.md")), "follow-writing-rules.md", role
      end
      rules = File.read(File.join(PROMPTS_DIR, "follow-writing-rules.md"))

      assert_includes rules, "writing-rules/SKILL.md"
      assert_includes rules, "nihongo/references/technical-writing.md"
    end
  end
end
