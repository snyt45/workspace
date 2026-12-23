-- 利用者が指した行: どのファイルのどの範囲か（バッファの名前、diffview、選択範囲、path:行 の形）。
local M = {}

local function current_view()
	local ok, view = pcall(function()
		return require("diffview.lib").get_current_view()
	end)
	return ok and view or nil
end

local function diffview_file(buf)
	local view = current_view()
	local layout = view and (view.cur_layout or (view.cur_entry and view.cur_entry.layout))
	for _, file in ipairs(layout and layout:files() or {}) do
		if file.bufnr == buf then
			return file
		end
	end
end

function M.in_diff()
	return current_view() ~= nil
end

function M.is_diff_buffer(buf)
	return vim.startswith(vim.api.nvim_buf_get_name(buf), "diffview://")
end

local function entry_of(view, file, buf)
	local found
	for _, entry in view.files:iter() do
		if view.adapter.ctx.toplevel .. "/" .. entry.path == file then
			for _, side in ipairs(entry.layout:files()) do
				if side.bufnr == buf then
					return entry
				end
			end
			found = found or entry
		end
	end
	return found
end

function M.show_in_diff(file, buf)
	local view = current_view()
	local entry = view and view.set_file and view.files and entry_of(view, file, buf)
	if not entry then
		return false
	end
	view:set_file(entry, true)
	vim.wait(5000, function()
		local swap = view:set_file_in_flight()
		return view.cur_entry == entry and (not swap or swap:is_done())
	end, 20)
	return true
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

function M.file_of(buf)
	local root, rel = M.where(buf)
	return rel ~= "(名前なし)" and not vim.startswith(rel, "diffview://") and (root .. "/" .. rel) or nil
end

return M
