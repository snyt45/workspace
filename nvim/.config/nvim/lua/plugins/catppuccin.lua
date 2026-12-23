return {
	"catppuccin/nvim",
	name = "catppuccin",
	priority = 1000,
	config = function()
		require("catppuccin").setup({
			flavour = "mocha",
			transparent_background = true,
			custom_highlights = function(colors)
				return {
					LineNr = { fg = colors.overlay0 },
					CursorLineNr = { fg = colors.lavender },
					CursorLine = { bg = colors.surface1 },
					InclineNormal = { fg = colors.text, bg = colors.surface0 },
					InclineNormalNC = { fg = colors.overlay1, bg = colors.mantle },
					-- 背景が透過だと張り付いた行が本文と見分けられないので、背景色を付ける
					TreesitterContext = { fg = "NONE", bg = colors.surface0 },
					TreesitterContextLineNumber = { fg = colors.overlay1, bg = colors.surface0 },
				}
			end,
		})
		vim.cmd.colorscheme("catppuccin")
	end,
}
