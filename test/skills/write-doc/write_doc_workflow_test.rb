require "minitest/autorun"
require "json"
require "open3"
require "tmpdir"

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

    it "読み手には、書き役の手元のページと問いを渡し、直し役には URL を渡す" do
      assert_equal({ "ページのファイル" => "/tmp/page.html", "ページが答える問い" => "何を選ぶか", "モデル" => "haiku" }, readers_input("readable"))
      assert_includes write_doc("readable").dig("prompts", "polish-page"), "url: #{page_url}"
    end

    it "読み手を走らせる役が、スクリプトの出力でない物を返したら、1回だけやり直し、読めなかった扱いにする" do
      result = write_doc("broken_runner")

      assert_equal 2, result.dig("calls", "run-readers")
      assert_equal true, result.dig("result", "fresh_eyes_failed")
    end

    def readers_input(scenario)
      JSON.parse(write_doc(scenario).dig("prompts", "run-readers")[/^- 入力: (\{.*\})$/, 1])
    end

    it "文書の読み手には、下書きの本文でなくファイルのパスと、読み手の説明と節の問いを渡し、直し役にも同じパスを渡す" do
      assert_equal({
        "文書のファイル" => "/tmp/draft.md",
        "この文書の読み手" => "議題",
        "節ごとの問い" => "- 問題: 困りごとを言う\n- 案: 案を言う",
        "モデル" => "haiku",
      }, readers_input("document"))
      assert_includes write_doc("document").dig("prompts", "polish-document"), "今の下書きのファイル: /tmp/draft.md"
    end

    it "models.read を指定すると、読み手のモデルに渡す" do
      assert_equal "sonnet", readers_input("document_with_model")["モデル"]
    end

    it "直し役が文書を返さなければ、空の文書を返さずに失敗する" do
      error = assert_raises(RuntimeError) { write_doc("document_empty_polish") }

      assert_includes error.message, "/tmp/draft.md"
    end

    it "run-readers の指示どおりに打つと、シェルに展開される文字も含めて、入力がそのままスクリプトに届く" do
      Dir.mktmpdir do |dir|
        File.write(File.join(dir, "draft.md"), "# 下書き\n")
        question = "- $HOME と `echo x` と $(echo y) を守るか"
        input = JSON.generate(readers_input("document").merge("文書のファイル" => File.join(dir, "draft.md"), "節ごとの問い" => question))
        command = File.read(File.join(PROMPTS_DIR, "run-readers.md"))[/^```\n(.*?)^```/m, 1]
          .sub("~/.claude/skills/write-doc/scripts/read_reviews.rb", File.join(PROMPTS_DIR, "../scripts/read_reviews.rb"))
          .sub("（入力）") { input }
        answer = { page_read: true, sections: [], stops: [], words: [] }
        File.write(File.join(dir, "answer"), JSON.generate(answer))
        seen = File.join(dir, "seen")
        out, err, status = Open3.capture3({ "READ_REVIEWS_COMMAND" => "cat >> #{seen}; cat #{dir}/answer" }, "bash", "-c", command)

        assert status.success?, err
        assert_empty err
        assert_equal "read_reviews", JSON.parse(out)["tool"]
        assert_includes File.read(seen), question
      end
    end

    it "指摘の数が合わない答えと、別の道具の出力は、使わずにやり直し、読めなかった扱いにする" do
      %w[document_wrong_count document_wrong_tool].each do |scenario|
        result = write_doc(scenario)

        assert_equal 2, result.dig("calls", "run-readers"), scenario
        assert_equal true, result.dig("result", "fresh_eyes_failed"), scenario
        assert_equal [], result.dig("result", "fresh_eyes", "stops"), scenario
      end
    end

    it "ページ型でも、直さなかった指摘は、理由つきで left に入り、数が返る" do
      result = write_doc("readable_nothing_fixed")["result"]

      assert_includes result["left"], "指摘1「指紋」: 的外れ"
      assert_equal({ "total" => 1, "fixed" => 0, "unfixed" => 1, "unaccounted" => [] }, result["findings"])
    end

    it "読み手を走らせる役が失敗して null を返しても、1回だけやり直し、読めなかった扱いにして最後まで進む" do
      result = write_doc("null_runner")

      assert_equal 2, result.dig("calls", "run-readers")
      assert_equal true, result.dig("result", "fresh_eyes_failed")
      assert_equal page_url, result.dig("result", "url")
    end

    it "直し役には指摘に番号を付けて渡し、直した番号と直さなかった番号を必ず返させる。書き役にはファイルを返させる" do
      document = write_doc("document")
      page = write_doc("readable")

      assert_includes document.dig("prompts", "polish-document"), "1. [stop]「止まった所」"
      assert_includes document.dig("prompts", "polish-document"), "2. [word]「指紋」"
      %w[fixed unfixed].each do |key|
        assert_includes document.dig("schemas", "polish-document", "required"), key
        assert_includes page.dig("schemas", "polish-page", "required"), key
      end
      assert_includes page.dig("schemas", "draft-page", "required"), "file"
      assert_includes document.dig("schemas", "draft-document", "required"), "file"
      assert_includes page.dig("schemas", "run-readers", "required"), "stdout"
    end

    it "直さなかった指摘は、理由つきで left に入り、数が返る" do
      result = write_doc("document_partly_fixed")["result"]

      assert_includes result["left"], "指摘2「指紋」: 的外れ"
      assert_includes result["left"], "下書きの残り"
      assert_includes result["left"], "直しの残り"
      assert_equal({ "total" => 2, "fixed" => 1, "unfixed" => 1, "unaccounted" => [] }, result["findings"])
    end

    it "直し役がどちらにも入れなかった指摘は、left に入り、番号が返る" do
      result = write_doc("document_dropped")["result"]

      assert_equal [2], result.dig("findings", "unaccounted")
      assert(result["left"].any? { it.start_with?("指摘2「指紋」") })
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

    it "ページの書き役に、大事な主張を1つの実験か実行で支え、条件・回数・結果を近くに書かせ、確かめられない主張は測っていないと書かせる" do
      prompt = File.read(File.join(PROMPTS_DIR, "draft-page.md"))

      assert_includes prompt, "公開する前に、いちばん大事な主張を1つ選び、やる前に結果を言い当てられない小さな実験か実物の実行を1つだけして"
      assert_includes prompt, "条件・回数・結果を主張の近くに書く"
      assert_includes prompt, "確かめられない主張は「測っていない」と書く"
      assert_operator prompt.lines.size, :<=, 16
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
