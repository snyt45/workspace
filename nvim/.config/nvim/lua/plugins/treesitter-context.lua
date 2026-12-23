-- スクロールしても、画面の上端がどのクラス・メソッドの中かを、定義行を上に残して示す（1行目がクラス、2行目がメソッド）
-- 何を残すか（クラス・メソッドだけ。if や case は残さない）は queries/<言語>/context.scm で決めている
return {
	"nvim-treesitter/nvim-treesitter-context",
	dependencies = { "nvim-treesitter/nvim-treesitter" },
	-- 起動時から有効にする（,uc は一時的に消したいとき用）
	lazy = false,
	keys = {
		{ "<leader>uc", "<cmd>TSContext toggle<cr>", desc = "[Context] 上に残す定義行の表示を切り替える" },
	},
	config = function()
		require("treesitter-context").setup({
			-- カーソルの位置ではなく、画面の一番上の行を基準にする。
			-- カーソル基準だと、カーソルが別のメソッドや空行にあるときに出たり消えたりする
			mode = "topline",
			-- 残すのは2行。1行目がクラス、2行目がメソッド。
			max_lines = 2,
			multiline_threshold = 1,
		})
	end,
}
