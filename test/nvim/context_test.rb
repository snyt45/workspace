require "minitest/autorun"
require_relative "../support/nvim_sandbox"

describe "nvim の、上に残す定義行と色の設定" do
  READ_QUERIES_AND_COLORS = <<~LUA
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
    local names = {}
    for name, hex in pairs(require("catppuccin.palettes").get_palette("mocha")) do names[tonumber(hex:sub(2), 16)] = name end
    local colors = {}
    for _, group in ipairs({ "InclineNormal", "InclineNormalNC", "TreesitterContext", "TreesitterContextLineNumber" }) do
      local hl = vim.api.nvim_get_hl(0, { name = group })
      colors[group] = { fg = names[hl.fg], bg = names[hl.bg] }
    end
    io.stdout:write(vim.json.encode({ queries = queries, colors = colors }))
  LUA

  sandbox = NvimSandbox.new
  config = sandbox.read_with_checkout_config(READ_QUERIES_AND_COLORS)
  sandbox.cleanup

  it "typescript と tsx は、javascript と同じ中身のクエリを読む" do
    javascript, typescript, tsx = config["queries"].values_at("javascript", "typescript", "tsx")
    assert_equal File.join(Sandbox::DOTFILES, "nvim/.config/nvim/queries/javascript/context.scm"), javascript["first_file"]
    assert_includes javascript["body"], "(method_definition)"
    assert_equal [javascript["body"]] * 2, [typescript["body"], tsx["body"]]
    assert_equal [true] * 3, [javascript, typescript, tsx].map { it["loads"] }
  end

  it "ファイル名の表示と、上に残した定義行に、色が付く" do
    assert_equal({
      "InclineNormal" => { "fg" => "text", "bg" => "surface0" },
      "InclineNormalNC" => { "fg" => "overlay1", "bg" => "mantle" },
      "TreesitterContext" => { "bg" => "surface0" },
      "TreesitterContextLineNumber" => { "fg" => "overlay1", "bg" => "surface0" }
    }, config["colors"])
  end
end
