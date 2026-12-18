require "minitest/autorun"
require "json"
require "open3"

describe "write-doc の workflow（type research）" do
  page_url = "https://example.test/artifact/abc"

  def run_workflow(scenario)
    workflow = File.expand_path("../../../harness/skills/write-doc/workflows/write-doc.js", __dir__)
    out, err, status = Open3.capture3("node", File.join(__dir__, "workflow_runner.mjs"), workflow, scenario)
    assert status.success?, err
    JSON.parse(out)
  end

  it "冷えた目の読み手の指示に、ページの URL が入る" do
    assert_includes run_workflow("readable").dig("prompts", "読む"), "url: #{page_url}"
  end

  it "直し役の指示にも、ページの URL が入る" do
    assert_includes run_workflow("readable").dig("prompts", "直す"), "url: #{page_url}"
  end

  it "読み手がページを読めた時は、読めなかった印を付けない" do
    result = run_workflow("readable")["result"]

    assert_equal false, result["cold_read_failed"]
  end

  it "読み手がページを読めなかった時は、返り値にそう書く" do
    result = run_workflow("unreadable")["result"]

    assert_equal true, result["cold_read_failed"]
  end

  it "読めなかった結果を、直し役に「止まった所は無し」として渡さない" do
    prompt = run_workflow("unreadable").dig("prompts", "直す")

    refute_includes prompt, "止まった所:\n- 無し"
    assert_includes prompt, "読めなかった"
  end

  it "書き役に、writing-rules の原則を読ませる" do
    prompt = run_workflow("readable").dig("prompts", "調べて書く")

    assert_includes prompt, "writing-rules/SKILL.md"
  end

  it "言葉だけを見る読み手が、今の読み手とは別に走る" do
    prompts = run_workflow("readable")["prompts"]

    assert_includes prompts["言葉"], "url: #{page_url}"
    refute_includes prompts["読む"], "word"
  end

  it "言葉の読み手の指摘が、返り値の cold_read に入り、直し役に渡る" do
    result = run_workflow("readable")
    stop = result.dig("result", "cold_read", "stops").first

    assert_equal "word", stop["kind"]
    assert_includes stop["why"], "ハッシュ値"
    assert_includes result.dig("prompts", "直す"), "[word]「指紋」"
  end

  it "言葉の読み手がページを読めなかった時も、読めなかった扱いにする" do
    result = run_workflow("unreadable")

    assert_equal true, result.dig("result", "cold_read_failed")
    assert_empty result.dig("result", "cold_read", "stops")
  end

  it "言葉の読み手だけが読めなかった時、今の読み手の指摘は残して直し役に渡し、読めなかった扱いにもする" do
    result = run_workflow("only_words_failed")

    assert_equal true, result.dig("result", "cold_read_failed")
    assert_equal ["stop"], result.dig("result", "cold_read", "stops").map { |s| s["kind"] }
    assert_includes result.dig("prompts", "直す"), "[stop]「止まった所」"
  end

  it "今の読み手だけが読めなかった時、言葉の指摘は残して直し役に渡し、読めなかった扱いにもする" do
    result = run_workflow("only_read_failed")

    assert_equal true, result.dig("result", "cold_read_failed")
    assert_equal ["word"], result.dig("result", "cold_read", "stops").map { |s| s["kind"] }
    assert_includes result.dig("prompts", "直す"), "[word]「指紋」"
  end

  it "書き役と直し役に、nihongo の技術文書の決まりも読ませる" do
    prompts = run_workflow("readable")["prompts"]

    ["調べて書く", "直す"].each do |label|
      assert_includes prompts[label], "nihongo/references/technical-writing.md"
    end
  end

  it "直し役に、writing-rules を読ませ、直せなかった所を left に書かせる" do
    prompt = run_workflow("readable").dig("prompts", "直す")

    assert_includes prompt, "writing-rules/SKILL.md"
    assert_includes prompt, "left"
  end
end
