-- 利用者が指した行: どのファイルのどの範囲か（バッファの名前、diffview、選択範囲、path:行 の形）。
local M = {}

local function diffview_file(buf)
	local ok, view = pcall(function()
		return require("diffview.lib").get_current_view()
	end)
	local layout = ok and view and (view.cur_layout or (view.cur_entry and view.cur_entry.layout))
	for _, file in ipairs(layout and layout:files() or {}) do
		if file.bufnr == buf then
			return file
		end
	end
end

function M.where(buf)
	local name = vim.api.nvim_buf_get_name(buf)
	if vim.startswith(name, "diffview://") then
		local file = diffview_file(buf)
		if file then
			local local_rev = require("diffview.vcs.rev").RevType.LOCAL
			local rev = file.rev and file.rev.type ~= local_rev and tostring(file.rev) or nil
			return file.adapter.ctx.toplevel, file.path, rev
		end
		return vim.fn.getcwd(), name
	end
	if name == "" then
		return vim.fn.getcwd(), "(名前なし)"
	end
	local dir = vim.fs.dirname(name)
	local top = vim.fn.systemlist({ "git", "-C", dir, "rev-parse", "--show-toplevel" })[1]
	if vim.v.shell_error ~= 0 or not top or top == "" then
		return dir, vim.fs.basename(name)
	end
	return top, vim.fs.relpath(top, name) or name
end

function M.range_here(mode)
	if mode ~= "x" then
		local l = vim.fn.line(".")
		return l, l
	end
	local a, b = vim.fn.line("v"), vim.fn.line(".")
	vim.cmd("normal! \27")
	return math.min(a, b), math.max(a, b)
end

function M.reference(file, cwd, first, last)
	local path = vim.fs.relpath(cwd, file) or file
	return first == last and ("%s:%d"):format(path, first) or ("%s:%d-%d"):format(path, first, last)
end

function M.path(root, rel)
	return rel ~= "(名前なし)" and (root .. "/" .. rel) or nil
end

function M.file_of(buf)
	local root, rel = M.where(buf)
	return M.path(root, rel)
end

return M
