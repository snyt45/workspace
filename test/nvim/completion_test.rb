require "minitest/autorun"
require_relative "../support/nvim_sandbox"

describe "nvim の挿入モードの Tab と Shift+Tab" do
  SNIPPET = 'lua vim.snippet.expand("foo(${1:aa}, ${2:bb})$0")'

  # 理由: 自動の補完は、キーがまとめて積まれていると候補を出さないので、間を空けて1つずつ送る
  def type(*steps, lines: [""])
    sandbox = NvimSandbox.new
    script = sandbox.write("type.lua", <<~LUA)
      vim.defer_fn(function() vim.cmd("cquit!") end, 10000)
      vim.api.nvim_buf_set_lines(0, 0, -1, false, vim.json.decode([==[#{lines.to_json}]==]))
      vim.api.nvim_win_set_cursor(0, { #{lines.size}, 0 })
      local steps = vim.json.decode([==[#{steps.to_json}]==])
      local function send(i)
        local step = steps[i]
        if not step then
          io.stdout:write(vim.json.encode(vim.api.nvim_get_current_line()))
          return vim.cmd("qa!")
        end
        if vim.startswith(step, "lua ") then vim.cmd(step) else vim.api.nvim_input(step) end
        vim.defer_fn(function() send(i + 1) end, 200)
      end
      vim.schedule(function() send(1) end)
    LUA
    result = sandbox.run(["nvim", "--headless", "-c", "luafile #{script}"], env: NvimSandbox::CHECKOUT_CONFIG_HOMES)
    assert result.success?, result.output
    line = JSON.parse(result.stdout)
    sandbox.cleanup
    line
  end

  it "欄に文字を打った後の Tab は、次の欄へ移る" do
    assert_equal "foo(XY, Z)", type("i", SNIPPET, "XY", "<Tab>", "Z")
  end

  it "2つ目の欄に文字を打った後の Shift+Tab は、前の欄へ戻る" do
    assert_equal "foo(Q, Z)", type("i", SNIPPET, "XY", "<Tab>", "Z", "<S-Tab>", "Q")
  end

  it "候補が出ている時の Tab は、次の候補を選ぶ" do
    assert_equal "alphabet", type("i", "alp", "<Tab>", lines: ["alphabet", ""])
  end

  it "欄を書いている間に候補が出ていれば、Tab は欄を移らず候補を選ぶ" do
    assert_equal "foo(alphabet, bb)", type("i", SNIPPET, "alp", "<Tab>", lines: ["alphabet", ""])
  end

  it "候補もスニペットも無い時の Tab は、タブを入れる" do
    assert_equal "\t", type("i", "<Tab>")
  end
end
