# nvim のキーマップのテスト。nvim を本物で起動して確かめる。
# 実行は python3 -B -m unittest discover -s ~/.dotfiles/scripts -v です。
from __future__ import annotations

import json
import subprocess
import unittest

LUA = r"""
local out = {}
for _, mode in ipairs({ "n", "x" }) do
  for _, m in ipairs(vim.api.nvim_get_keymap(mode)) do
    if m.lhs:match("^ ?[,]") or m.lhs:match("^<Space>") then
      out[#out + 1] = { mode = mode, lhs = m.lhs }
    end
  end
end
io.stdout:write(vim.json.encode(out))
"""


def leader_keys() -> list[dict[str, str]]:
    r = subprocess.run(
        ["nvim", "--headless", "-c", "lua " + LUA.replace("\n", " "), "+qa"],
        capture_output=True,
        text=True,
        timeout=60,
        check=False,
    )
    return json.loads(r.stdout)


class LeaderKeys(unittest.TestCase):
    def test_no_leader_key_is_the_start_of_another(self) -> None:
        # 前方一致があると、短い方を打つたびに timeoutlen（1秒）待たされる。
        keys = leader_keys()
        self.assertGreater(len(keys), 5, "キーを1つも読めていない")
        clash = [
            f"{a['mode']}:{a['lhs']} < {b['lhs']}"
            for a in keys
            for b in keys
            if a["mode"] == b["mode"] and len(b["lhs"]) > len(a["lhs"]) and b["lhs"].startswith(a["lhs"])
        ]
        self.assertEqual(clash, [])


if __name__ == "__main__":
    unittest.main()
