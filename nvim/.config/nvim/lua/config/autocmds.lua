local autocmd = vim.api.nvim_create_autocmd

-- ターミナルを開いたら自動でターミナルモードに入る
autocmd("TermOpen", {
	command = "startinsert",
})


