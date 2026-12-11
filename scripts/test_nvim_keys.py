# nvim のキーマップのテスト。nvim を本物で起動して確かめる。
# 実行は python3 -B -m unittest discover -s ~/.dotfiles/scripts -v です。
from __future__ import annotations

import json
import re
import subprocess
import unittest
from pathlib import Path

# このファイル自身を開き、バッファに後から付くキーも集める。gitsigns は開いた後にキー（]c など）を付けるので、それを待つ。
# LSP は動かさず、つないだ合図（LspAttach）だけを出して、LSP 用のキーを付けさせる。
# 1行に連ねて -c で渡すので、Lua のコメントは書かない。
LUA = r"""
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
"""

LEADER = re.compile(r"^ ?,|^<Space>")


def keymaps() -> list[dict[str, str]]:
    r = subprocess.run(
        ["nvim", "--headless", str(Path(__file__)), "-c", "lua " + LUA.replace("\n", " "), "+qa"],
        capture_output=True,
        text=True,
        timeout=60,
        check=False,
    )
    return json.loads(r.stdout)


class Keymaps(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.keys = keymaps()

    def test_keys_added_to_the_buffer_are_read(self) -> None:
        # 読めていなければ、下のかぶりの検査は何も見ずに通ってしまう
        for lhs, by in (("gd", "LSP"), (",gb", "gitsigns")):
            with self.subTest(by):
                self.assertIn({"mode": "n", "lhs": lhs, "scope": "buffer"}, self.keys, f"{by} が付けるキーを読めていない")

    def test_no_key_is_the_start_of_another(self) -> None:
        # 前方一致があると、短い方を打つたびに timeoutlen（1秒）待たされる。
        # 見るのは leader のキーどうしと、バッファに後から付くキー（LSP・gitsigns）を含む組。
        # Neovim とプラグインのグローバルな既定どうし（gc と gcc など）は、わざと重ねてあるので見ない
        self.assertGreater(len([k for k in self.keys if LEADER.match(k["lhs"])]), 5, "leader のキーを読めていない")
        clash = sorted(
            {
                f"{a['mode']}:{a['lhs']}（{a['scope']}） < {b['lhs']}（{b['scope']}）"
                for a in self.keys
                for b in self.keys
                if a["mode"] == b["mode"]
                and len(b["lhs"]) > len(a["lhs"])
                and b["lhs"].startswith(a["lhs"])
                and ((LEADER.match(a["lhs"]) and LEADER.match(b["lhs"])) or "buffer" in (a["scope"], b["scope"]))
            }
        )
        self.assertEqual(clash, [])


if __name__ == "__main__":
    unittest.main()
