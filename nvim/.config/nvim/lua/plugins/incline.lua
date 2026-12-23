return {
	"b0o/incline.nvim",
	dependencies = { "nvim-tree/nvim-web-devicons" },
	event = "VeryLazy",
	config = function()
		local devicons = require("nvim-web-devicons")
		local C = require("catppuccin.palettes").get_palette("mocha")

		require("incline").setup({
			window = {
				winhighlight = {
					active = { Normal = "InclineNormal" },
					inactive = { Normal = "InclineNormalNC" },
				},
			},
			render = function(props)
				local full = vim.api.nvim_buf_get_name(props.buf)
				if full == "" then
					return { { "[No Name]" } }
				end
				local relative = vim.fn.fnamemodify(full, ":~:.")
				local filename = vim.fn.fnamemodify(relative, ":t")
				local dir = vim.fn.fnamemodify(relative, ":h")
				dir = (dir == "." or dir == "") and "" or (dir .. "/")
				local ext = vim.fn.fnamemodify(filename, ":e")
				local icon, color = devicons.get_icon_color(filename, ext, { default = true })
				return {
					{ icon,       guifg = color },
					{ " " .. dir, guifg = C.overlay0 },
					{ filename },
				}
			end,
		})
	end,
}
