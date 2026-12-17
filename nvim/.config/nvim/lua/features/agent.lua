-- 同じタブの Claude Code へ行の参照と指示を送り、コメントを溜めてまとめて送る（キーは M.setup と cheatsheet）。
local K = require("features.card")
local T = require("features.terminal")
local Target = require("features.target")

local M = {}

local PROMPT = "❯ "

local function warn(message)
	vim.notify(message, vim.log.levels.WARN)
end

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
	K.input({ prompt = PROMPT, default = card.text }, function(text)
		if card.dead then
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
		return warn("a card is already here")
	elseif not Target.file_of(buf) then
		return warn("no file to reference")
	end
	K.input({ prompt = PROMPT }, function(text)
		if text then
			add_comment(buf, first, last, text)
		end
	end)
end

local function list_comments()
	local list = comments()
	if #list == 0 then
		return vim.notify("no comments")
	end
	local function label(card)
		return ("%s:%s  %s"):format(vim.fn.fnamemodify(card.file, ":~:."), K.span(card), vim.split(card.text, "\n")[1])
	end
	vim.ui.select(list, { prompt = "❯", format_item = label }, function(card)
		if not card then
			return
		end
		vim.ui.select({ "edit", "delete" }, { prompt = "❯" }, function(action)
			if action == "edit" then
				edit_comment(card)
			elseif action == "delete" then
				K.close(card)
			end
		end)
	end)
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
		on_error = warn,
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
		return warn("no file to reference")
	end
	local function deliver(instruction)
		T.deliver({
			submit = submit,
			build = function(agent)
				return Target.reference(file, agent.cwd or "", first, last) .. " " .. (instruction or "")
			end,
			on_error = warn,
			on_sent = function(agent)
				vim.notify(("%s %s"):format(submit and "sent to" or "pasted to", agent.address))
			end,
		})
	end
	if not submit then
		return deliver()
	end
	K.input({ prompt = PROMPT }, function(instruction)
		if instruction then
			deliver(instruction)
		end
	end)
end

function M.setup()
	K.setup()
	local scope = { n = "今の行", x = "選んだ行" }
	for _, mode in ipairs({ "n", "x" }) do
		vim.keymap.set(mode, "<leader>a", function()
			reference_here(mode, true)
		end, { desc = "[Agent] 行の参照と指示を Claude Code に送る（" .. scope[mode] .. "）" })
		vim.keymap.set(mode, "<leader>A", function()
			reference_here(mode, false)
		end, { desc = "[Agent] 行の参照を Claude Code の入力欄に入れる（" .. scope[mode] .. "）" })
		vim.keymap.set(mode, "<leader>m", function()
			comment(mode)
		end, { desc = "[Agent] 行にコメントを付けて溜める（" .. scope[mode] .. "）" })
	end
	vim.keymap.set("n", "<leader>M", list_comments, { desc = "[Agent] 溜めたコメントの一覧（編集・削除）" })
	vim.keymap.set("n", "<leader>s", function()
		send_comments(true)
	end, { desc = "[Agent] 溜めたコメントをまとめて送る" })
	vim.keymap.set("n", "<leader>S", function()
		send_comments(false)
	end, { desc = "[Agent] 溜めたコメントをまとめて入力欄に貼る" })
end

return M
