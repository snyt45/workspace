require "json"
require_relative "sandbox"

class NvimSandbox < Sandbox
  Keymap = Data.define(:mode, :lhs, :scope)

  # 理由: gitsigns は開いた後でバッファにキー（]c など）を付けるので、vim.wait で待つ
  READ_KEYMAPS = <<~LUA
    local buf = vim.api.nvim_get_current_buf()
    vim.wait(5000, function() return vim.fn.maparg("]c", "n", false, true).buffer == 1 end, 50)
    vim.api.nvim_exec_autocmds("LspAttach", { buffer = buf, data = { client_id = -1 } })
    local out = {}
    for _, mode in ipairs({ "n", "x" }) do
      for _, m in ipairs(vim.api.nvim_get_keymap(mode)) do
        out[#out + 1] = { mode = mode, lhs = m.lhs, scope = "global" }
      end
      for _, m in ipairs(vim.api.nvim_buf_get_keymap(buf, mode)) do
        out[#out + 1] = { mode = mode, lhs = m.lhs, scope = "buffer" }
      end
    end
    io.stdout:write(vim.json.encode(out))
  LUA

  def keymaps_on_a_tracked_file
    result = run(["nvim", "--headless", File.join(DOTFILES, "README.md"), "-c", "lua #{READ_KEYMAPS.tr("\n", ' ')}", "+qa"], chdir: DOTFILES, env: READ_ONLY_HOMES)
    JSON.parse(result.stdout, symbolize_names: true).map { Keymap.new(**it) }
  end
end
