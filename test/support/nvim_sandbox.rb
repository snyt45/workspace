require "json"
require_relative "../../harness/test/sandbox"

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

  CHECKOUT_CONFIG_HOMES = READ_ONLY_HOMES.merge("XDG_CONFIG_HOME" => File.join(DOTFILES, "nvim/.config"))

  def keymaps_on_a_tracked_file
    read_with_checkout_config(READ_KEYMAPS, file: File.join(DOTFILES, "README.md")).map { Keymap.new(**it.transform_keys(&:to_sym)) }
  end

  def read_with_checkout_config(lua, file: nil, chdir: DOTFILES)
    JSON.parse(run_with_checkout_config(lua, file:, chdir:).stdout)
  end

  def run_with_checkout_config(lua, file: nil, chdir: DOTFILES)
    run(["nvim", "--headless", *file, "-c", "lua #{lua.tr("\n", ' ')}", "+qa"], chdir:, env: CHECKOUT_CONFIG_HOMES)
  end
end
