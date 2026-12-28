require "minitest/autorun"
require_relative "../support/nvim_sandbox"

describe "nvim の、上に残す定義行の設定" do
  READ_QUERIES = <<~LUA
    vim.api.nvim_exec_autocmds("User", { pattern = "VeryLazy" })
    local queries = {}
    for _, lang in ipairs({ "javascript", "typescript", "tsx" }) do
      local files = vim.treesitter.query.get_files(lang, "context")
      local lines = {}
      for _, file in ipairs(files) do
        for _, line in ipairs(vim.fn.readfile(file)) do
          if not vim.startswith(line, ";") then lines[#lines + 1] = line end
        end
      end
      queries[lang] = { first_file = files[1], body = table.concat(lines, "\\n"), loads = vim.treesitter.query.get(lang, "context") ~= nil }
    end
    io.stdout:write(vim.json.encode({ queries = queries }))
  LUA

  sandbox = NvimSandbox.new
  config = sandbox.read_with_checkout_config(READ_QUERIES)
  sandbox.cleanup

  it "typescript と tsx は、javascript と同じ中身のクエリを読む" do
    javascript, typescript, tsx = config["queries"].values_at("javascript", "typescript", "tsx")
    assert_equal File.join(Sandbox::DOTFILES, "nvim/.config/nvim/queries/javascript/context.scm"), javascript["first_file"]
    assert_includes javascript["body"], "(method_definition)"
    assert_equal [javascript["body"]] * 2, [typescript["body"], tsx["body"]]
    assert_equal [true] * 3, [javascript, typescript, tsx].map { it["loads"] }
  end
end
