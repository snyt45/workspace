require "minitest/autorun"
require_relative "../support/nvim_sandbox"

describe "nvim の Preview（features.preview の toggle）" do
  DOC = ->(kind) { { result: { value: { spaces: [{ tabs: [{ id: "tb1", root: { type: kind, children: [{ id: "p1" }, { id: "p0" }] } }] }] } } }.to_json + "\n" }

  def toggle(sandbox, file:, terminal: "t9", layout: "row", spaces: [{ tabs: [{ id: "tb1", terminals: [{ terminal: "t9", pane: "p1" }] }] }])
    sandbox.fake_command("herdr-app", replies: {
      "ls" => (spaces && { spaces: }).to_json,
      "do pane.split" => { pane: "p2" }.to_json,
      "status" => { tab: "tb1" }.to_json
    })
    sandbox.fake_command("hc", replies: { "connect" => DOC.(layout) }, then_ruby: "STDIN.read")
    path = sandbox.write(file, "# memo\n")
    script = sandbox.write("drive.lua", <<~LUA)
      vim.opt.rtp:append("#{File.join(Sandbox::DOTFILES, 'nvim/.config/nvim')}")
      local messages = {}
      vim.notify = function(msg) messages[#messages + 1] = msg end
      vim.cmd("edit #{path}")
      require("features.preview").toggle()
      io.stdout:write(vim.json.encode(messages))
    LUA
    result = sandbox.run(["nvim", "--headless", "--clean", "-l", script], env: { "HC_TERMINAL_ID" => terminal })
    flunk result.output unless result.success?
    JSON.parse(result.stdout)
  end

  def herdr_calls(sandbox) = sandbox.calls("herdr-app").map { |argv| argv.map { it.start_with?("{") ? JSON.parse(it) : it } }

  it "Markdown を、nvim の枠と逆の向きに割って file-preview を出し、端末に目印を付けて裏に回し、プレビューへフォーカスする" do
    sandbox = NvimSandbox.new
    messages = toggle(sandbox, file: "memo.md")
    split = ["do", "pane.split", { "pane" => "p1", "direction" => "down", "mod" => "file-preview", "props" => { "preview" => sandbox.path("memo.md"), "tab" => "tb1" } }]
    assert_equal [], messages
    assert_equal [%w[ls], split, ["do", "terminal.park", { "terminal" => "t9" }], %w[status], ["do", "pane.focus", { "pane" => "p2" }]], herdr_calls(sandbox)
    assert_includes sandbox.calls("hc"), %w[label t9 preview-back.pane=p2 preview-back.tab=tb1]
    sandbox.cleanup
  end

  it "縦に並ぶ枠（column）の中なら、右に割る" do
    sandbox = NvimSandbox.new
    toggle(sandbox, file: "memo.md", layout: "column")
    assert_equal "right", herdr_calls(sandbox)[1][2]["direction"]
    sandbox.cleanup
  end

  it "herdr-app の一覧が null なら、例外を出さずに警告し、画面を分けない" do
    sandbox = NvimSandbox.new
    assert_equal ["この nvim のペインが herdr-app に見つかりません"], toggle(sandbox, file: "memo.md", spaces: nil)
    assert_equal [%w[ls]], herdr_calls(sandbox)
    sandbox.cleanup
  end

  it "herdr-app の外・Markdown と画像以外では、何も開かず理由を出す" do
    sandbox = NvimSandbox.new
    assert_equal ["プレビューは herdr-app の中の nvim でだけ使えます"], toggle(sandbox, file: "memo.md", terminal: nil)
    assert_equal ["プレビューできるのは Markdown と画像です"], toggle(sandbox, file: "app.rb")
    assert_equal [], herdr_calls(sandbox)
    sandbox.cleanup
  end
end
