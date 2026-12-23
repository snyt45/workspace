-- ==========================================================================
-- レビューモード
-- vim.g.review_base を中心に、Diffview が同じbaseを参照する
-- ==========================================================================

local M = {}

local function start_with(base)
	vim.g.review_base = base
	vim.notify("Review: " .. base)
	M.code_diff()
end

local function refs(...)
	local format = "--format=%(refname:short)%09%(objectname:short)%09%(HEAD)%09%(contents:subject)"
	return vim.tbl_map(function(line)
		local branch, commit, head, msg = line:match("^(.-)\t(.-)\t(.-)\t(.*)$")
		return { text = branch .. " " .. msg, branch = branch, commit = commit, msg = msg, current = head == "*", cwd = vim.fn.getcwd() }
	end, vim.fn.systemlist({ "git", "for-each-ref", "--sort=-committerdate", format, ... }))
end

local function bases()
	local others = vim.tbl_filter(function(ref) return not ref.current end, refs("refs/heads"))
	return vim.list_extend(refs("refs/remotes/origin/main"), others)
end

vim.api.nvim_create_user_command("ReviewStart", function(opts)
	if opts.args ~= "" then
		start_with(opts.args)
		return
	end
	Snacks.picker.pick({
		title = "いまのブランチと比べる相手",
		items = bases(),
		format = "git_branch",
		preview = "git_log",
		confirm = function(picker, item)
			picker:close()
			if item then start_with(item.branch) end
		end,
	})
end, { nargs = "?", desc = "[Review] レビューモード開始" })

vim.api.nvim_create_user_command("ReviewEnd", function()
	vim.g.review_base = nil
	pcall(vim.cmd, "DiffviewClose")
	vim.notify("Review off")
end, { desc = "[Review] レビューモード終了" })

-- <leader>gg: 全差分 (モード時はbase適用)
function M.code_diff()
	local base = vim.g.review_base
	if base then
		vim.cmd("DiffviewOpen " .. base .. "...HEAD --imply-local")
	else
		vim.cmd("DiffviewOpen")
	end
end

-- <leader>gf: 現在バッファの単一ファイル差分 (モード時はbase適用)
-- ファイル名が空のバッファ(パネル等)だとpathspecが空になり全差分が開いてしまうためガードする
function M.code_diff_file()
	local file = vim.api.nvim_buf_get_name(0)
	if vim.bo.buftype ~= "" or file == "" or file:match("^diffview://") then
		vim.notify("ファイルバッファで実行してください", vim.log.levels.WARN)
		return
	end
	-- 未追跡ファイルには差分が存在しない
	if vim.system({ "git", "ls-files", "--error-unmatch", file }, { cwd = vim.fs.dirname(file) }):wait().code ~= 0 then
		vim.notify("未追跡ファイルのため差分はありません", vim.log.levels.WARN)
		return
	end
	local base = vim.g.review_base
	file = vim.fn.fnameescape(file)
	-- diffviewはuntracked一覧にpathspecを適用せず全件混ぜてくるため明示的に除外する
	if base then
		vim.cmd("DiffviewOpen " .. base .. "...HEAD --imply-local --untracked-files=no -- " .. file)
	else
		vim.cmd("DiffviewOpen --untracked-files=no -- " .. file)
	end
end

return M
