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
end
