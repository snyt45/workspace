-- 同じタブの Claude Code へ行の参照と指示を送り、コメントを溜めてまとめて送る（キーは M.setup と cheatsheet）。
local K = require("features.card")
local T = require("features.terminal")
local Target = require("features.target")

local M = {}

local function comments()
	return vim.tbl_filter(function(card)
		return card.kind == "comment"
	end, K.cards)
end

local function show_comment(card)
	K.set_body(card, vim.split(card.text, "\n", { plain = true }))
	K.layout(card, true)
end

local function add_comment(buf, first, last, text)
	local card = {
		buf = buf, kind = "comment", file = Target.file_of(buf), text = text,
		heading = function(c)
			return "%#AskHead# ❯%#AskHint#  " .. K.span(c)
		end,
	}
	K.open(card, first, last)
	show_comment(card)
end

local function edit_comment(card)
	K.hide(card, true)
	K.input({ prompt = K.AGENT_PROMPT, default = card.text }, function(text)
		if not K.alive(card) then
			return
		end
		K.hide(card, false)
		if text then
			card.text = text
			show_comment(card)
		end
	end)
end

local function comment(mode)
	local buf = vim.api.nvim_get_current_buf()
	if K.leave(mode, buf) then
		return
	end
	local first, last = Target.range_here(mode)
	local here = K.overlapping(buf, first, last)
	if here and here.kind == "comment" then
		return edit_comment(here)
	elseif here then
		return K.warn("a card is already here")
	elseif not Target.file_of(buf) then
		return K.warn("no file to reference")
	end
	K.input({ prompt = K.AGENT_PROMPT }, function(text)
		if text then
			add_comment(buf, first, last, text)
		end
	end)
end

local function put_cursor(win, card)
	vim.api.nvim_set_current_win(win)
	local first = K.rows_of(card)
	vim.api.nvim_win_set_cursor(win, { math.min(first + 1, vim.api.nvim_buf_line_count(0)), 0 })
	vim.cmd("normal! zv")
	K.layout(card, true)
end

local function jump(card)
	local win = vim.fn.bufwinid(card.buf)
	if win == -1 and Target.show_in_diff(card.file, card.buf) then
		win = vim.fn.bufwinid(card.buf)
	end
	if win == -1 then
		if Target.in_diff() then
			vim.cmd("tabnew")
			vim.bo.bufhidden = "wipe"
			vim.wo.winfixbuf = false
		end
		if not Target.is_diff_buffer(card.buf) then
			vim.bo[card.buf].buflisted = true
		end
		vim.cmd.buffer(card.buf)
		win = vim.api.nvim_get_current_win()
	end
	put_cursor(win, card)
end

local function label(card)
	return ("%s:%s  %s"):format(vim.fn.fnamemodify(card.file, ":~:."), K.span(card), vim.split(card.text, "\n")[1])
end

local function code_of(card)
	if vim.api.nvim_buf_is_loaded(card.buf) then
		return vim.api.nvim_buf_get_lines(card.buf, 0, -1, false)
	end
	return vim.fn.filereadable(card.file) == 1 and vim.fn.readfile(card.file) or {}
end

local function list_item(card)
	local first, last = K.rows_of(card)
	local lines = code_of(card)
	return {
		text = label(card),
		preview = { text = table.concat(lines, "\n"), ft = vim.filetype.match({ filename = card.file }) },
		pos = { first + 1, 0 },
		end_pos = { last + 1, #(lines[last + 1] or "") },
	}
end

local function list_comments()
	K.leave("n", vim.api.nvim_get_current_buf())
	if #comments() == 0 then
		return vim.notify("no comments")
	end
	-- 理由: picker:selected は item を写して返すので、カードは item に持たせず番号で引く
	local listed = {}
	local function go(picker, item, after)
		picker:close()
		local card = item and listed[item.id]
		if not card then
			return
		end
		vim.schedule(function()
			if K.alive(card) then
				jump(card)
				if after then
					after(card)
				end
			end
		end)
	end
	Snacks.picker.pick({
		title = "Enter:移る Ctrl+e:直す Ctrl+x:消す Tab:選ぶ",
		finder = function()
			listed = comments()
			local items = {}
			for id, card in ipairs(listed) do
				items[id] = list_item(card)
				items[id].id = id
			end
			return items
		end,
		format = function(item)
			return { { item.text } }
		end,
		preview = "preview",
		confirm = function(picker, item)
			go(picker, item)
		end,
		actions = {
			comment_edit = function(picker, item)
				go(picker, item, edit_comment)
			end,
			comment_delete = function(picker)
				for _, item in ipairs(picker:selected({ fallback = true })) do
					K.close(listed[item.id])
				end
				if #comments() == 0 then
					return picker:close()
				end
				picker.list:set_selected()
				picker:refresh()
			end,
		},
		win = {
			input = { keys = {
				["<C-e>"] = { "comment_edit", mode = { "n", "i" } },
				["<C-x>"] = { "comment_delete", mode = { "n", "i" } },
			} },
			list = { keys = { ["<C-e>"] = "comment_edit", ["<C-x>"] = "comment_delete" } },
		},
	})
end

local function reference_of(card, agent)
	local first, last = K.rows_of(card)
	return Target.reference(card.file, agent.cwd or "", first + 1, last + 1)
end

local function send_comments(submit)
	local list = comments()
	if #list == 0 then
		return vim.notify("no comments")
	end
	T.deliver({
		submit = submit,
		build = function(agent)
			local lines = {}
			for _, card in ipairs(list) do
				table.insert(lines, reference_of(card, agent) .. " " .. card.text)
			end
			return table.concat(lines, "\n")
		end,
		on_error = K.warn,
		on_sent = function(agent)
			for _, card in ipairs(list) do
				K.close(card)
			end
			vim.notify(("%s %d comment(s) to %s"):format(submit and "sent" or "pasted", #list, agent.address))
		end,
	})
end

local function reference_here(mode, submit)
	local buf = vim.api.nvim_get_current_buf()
	if K.leave(mode, buf) then
		return
	end
	local first, last = Target.range_here(mode)
	local file = Target.file_of(buf)
	if not file then
		return K.warn("no file to reference")
	end
	local function deliver(instruction)
		T.deliver({
			submit = submit,
			build = function(agent)
				return Target.reference(file, agent.cwd or "", first, last) .. " " .. (instruction or "")
			end,
			on_error = K.warn,
			on_sent = function(agent)
				vim.notify(("%s %s"):format(submit and "sent to" or "pasted to", agent.address))
			end,
		})
	end
	if not submit then
		return deliver()
	end
	K.input({ prompt = K.AGENT_PROMPT }, function(instruction)
		if instruction then
			deliver(instruction)
		end
	end)
end

function M.setup()
	K.setup()
	for _, mode in ipairs({ "n", "x" }) do
		vim.keymap.set(mode, "<leader>a", function()
			reference_here(mode, true)
		end, { desc = "[Agent] 行の参照と指示を Claude Code に送る（" .. K.SCOPE[mode] .. "）" })
		vim.keymap.set(mode, "<leader>A", function()
			reference_here(mode, false)
		end, { desc = "[Agent] 行の参照を Claude Code の入力欄に入れる（" .. K.SCOPE[mode] .. "）" })
		vim.keymap.set(mode, "<leader>m", function()
			comment(mode)
		end, { desc = "[Agent] 行にコメントを付けて溜める（" .. K.SCOPE[mode] .. "）" })
	end
	vim.keymap.set("n", "<leader>M", list_comments, { desc = "[Agent] 溜めたコメントの一覧（移動・編集・削除）" })
	vim.keymap.set("n", "<leader>s", function()
		send_comments(true)
	end, { desc = "[Agent] 溜めたコメントをまとめて送る" })
	vim.keymap.set("n", "<leader>S", function()
		send_comments(false)
	end, { desc = "[Agent] 溜めたコメントをまとめて入力欄に貼る" })
end

return M
