require "minitest/autorun"
require_relative "../support/nvim_sandbox"

describe "nvim の herdr-mods のプレビューの読み込み" do
  READ_PREVIEW_COMMAND = <<~LUA
    io.stdout:write(vim.json.encode({ command = vim.fn.exists(":HerdrPreview") == 2 }))
  LUA

  def start(sandbox) = sandbox.run_with_checkout_config(READ_PREVIEW_COMMAND)

  it "mod の入れ先に nvim プラグインがあれば、HerdrPreview コマンドが使える" do
    sandbox = NvimSandbox.new
    sandbox.write(".sandbox-home/.config/herdr-app/mods/preview-back/nvim/lua/herdr_preview.lua", <<~LUA)
      return { setup = function() vim.api.nvim_create_user_command("HerdrPreview", function() end, {}) end }
    LUA
    result = start(sandbox)
    assert_equal ["", { "command" => true }], [result.stderr, JSON.parse(result.stdout)]
    sandbox.cleanup
  end

  it "入れ先のフォルダが無ければ、エラーを出さずに起動する" do
    sandbox = NvimSandbox.new
    result = start(sandbox)
    assert_equal ["", { "command" => false }], [result.stderr, JSON.parse(result.stdout)]
    sandbox.cleanup
  end
end
