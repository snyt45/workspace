require "minitest/autorun"
require_relative "../support/obsidian_link_sandbox"

describe "obsidian_link" do
  let(:sandbox) { ObsidianLinkSandbox.new }
  after { sandbox.cleanup }

  it "vault に .md を新しく作ったら、Obsidian で開き、開き直すコマンドを応答に載せさせる" do
    note = File.join(sandbox.vault, "Atlas", "メモ.md")

    result = sandbox.claude_wrote(note, "create")

    assert_equal [note], sandbox.opened_files
    context = result.json.dig("hookSpecificOutput", "additionalContext")
    assert_includes context, %(`! obs "#{note}"`)
    assert_equal "PostToolUse", result.json.dig("hookSpecificOutput", "hookEventName")
  end

  it "既存のノートの上書きでは何もしない" do
    result = sandbox.claude_wrote(File.join(sandbox.vault, "メモ.md"), "update")

    assert_nil result.json
    assert_empty sandbox.opened_files
  end

  it "vault の外のファイルと、.md でないファイルでは何もしない" do
    [File.join(sandbox.vault + "-other", "メモ.md"), File.join(sandbox.vault, "画像.png")].each do |file|
      result = sandbox.claude_wrote(file, "create")

      assert_nil result.json, file
    end
    assert_empty sandbox.opened_files
  end
end
