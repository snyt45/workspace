local dir = vim.fn.expand("~/.config/herdr-app/mods/preview-back/nvim")
return {
	dir = dir,
	name = "herdr-preview",
	cond = vim.fn.isdirectory(dir) == 1,
	lazy = false,
	config = function() require("herdr_preview").setup() end,
}
