require "minitest/autorun"
require_relative "../support/obsidian_link_sandbox"

describe "obsidian_link" do
  before { @s = ObsidianLinkSandbox.new }
  after { @s.remove }

  it "vault に .md を新しく作ったら、Obsidian で開き、開き直すコマンドを応答に載せさせる" do
    note = File.join(@s.vault, "Atlas", "メモ.md")

    result = @s.write(note, "create")

    assert_equal [note], @s.opened_files
    context = result.json.dig("hookSpecificOutput", "additionalContext")
    assert_includes context, %(`! obs "#{note}"`)
    assert_equal "PostToolUse", result.json.dig("hookSpecificOutput", "hookEventName")
  end

  it "既存のノートの上書きでは何もしない" do
    result = @s.write(File.join(@s.vault, "メモ.md"), "update")

    assert_nil result.json
    assert_empty @s.opened_files
  end

  it "vault の外のファイルと、.md でないファイルでは何もしない" do
    [File.join(@s.vault + "-other", "メモ.md"), File.join(@s.vault, "画像.png")].each do |file|
      result = @s.write(file, "create")

      assert_nil result.json, file
    end
    assert_empty @s.opened_files
  end
end
