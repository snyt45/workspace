-- 聞く機能（ask.lua）と Claude Code へ送る機能（agent.lua）が分け合う、見た目と入力の部品。
-- 描く部品: カード（聞いた行の下の角丸の窓。下のコードは virt_lines で押し下がる）と入力欄（Enter で送る、Shift+Enter か Ctrl+J で改行、Esc で取り消し）。
-- K.open(card, first, last) の card: { buf, kind, heading = function(card), keys = function(body), minimal = function(card), on_close = function(card) }
local K = {}

local NS = vim.api.nvim_create_namespace("ask")
K.cards = {}
K.AGENT_PROMPT = "❯ "
K.SCOPE = { n = "今の行", x = "選んだ行" }
local WINHIGHLIGHT = "Normal:AskBody,NormalNC:AskBody,NormalFloat:AskBody,EndOfBuffer:AskBody,WinBar:AskHead,WinBarNC:AskHead,FloatBorder:AskBorder"

local MARGIN = 1
local PAD = 1

local function define_highlights()
	local ok, C = pcall(function()
		return require("catppuccin.palettes").get_palette("mocha")
	end)
	if not ok then
		return
	end
	local function mix(a, b, weight)
		local out = "#"
		for i = 2, 6, 2 do
			local x, y = tonumber(a:sub(i, i + 1), 16), tonumber(b:sub(i, i + 1), 16)
			out = out .. ("%02x"):format(math.floor(x + (y - x) * weight + 0.5))
		end
		return out
	end
	local aside = C.pink
	local card = mix(C.base, aside, 0.05)
	local set = vim.api.nvim_set_hl
	set(0, "AskBody", { fg = C.text, bg = card })
	set(0, "AskBorder", { fg = mix(C.base, aside, 0.53) })
	set(0, "AskBorderFocus", { fg = aside })
	set(0, "AskHead", { fg = aside, bg = card, bold = true })
	set(0, "AskHeadMeta", { fg = C.overlay1, bg = card })
	set(0, "AskHint", { fg = C.overlay0, bg = card })
	set(0, "AskSpin", { fg = aside, bg = card })
	set(0, "AskBad", { fg = C.red, bg = card })
	set(0, "AskUser", { fg = aside, bg = card, bold = true })
	set(0, "AskCode", { bg = C.surface0 })
	set(0, "AskRange", { bg = mix(C.base, aside, 0.10) })
	set(0, "AskRangeNr", { fg = aside, bold = true })
end

function K.warn(message)
	vim.notify(message, vim.log.levels.WARN)
end

function K.alive(card)
	return not card.dead
end

function K.input(opts, on_done)
	local origin = vim.api.nvim_get_current_win()
	local buf = vim.api.nvim_create_buf(false, true)
	vim.bo[buf].bufhidden = "wipe"
	local width = math.max(20, math.min(80, vim.o.columns - 8))
	local icon_width = vim.fn.strdisplaywidth(opts.prompt)
	local win = vim.api.nvim_open_win(buf, true, {
		relative = "cursor", row = 1, col = 0, width = width, height = 1, style = "minimal", border = "rounded",
	})
	vim.wo[win].wrap = true
	vim.wo[win].winhighlight = WINHIGHLIGHT .. ",FloatBorder:AskBorderFocus"
	vim.wo[win].statuscolumn = ("%%#AskHead#%%{v:lnum==1&&v:virtnum==0?'%s':'%s'}%%#AskBody#"):format(opts.prompt, (" "):rep(icon_width))
	if opts.default then
		vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(opts.default, "\n", { plain = true }))
	end

	local finished = false
	local function finish(submit)
		if finished then
			return
		end
		finished = true
		local text = submit and vim.trim(table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")) or ""
		vim.cmd("stopinsert")
		if vim.api.nvim_win_is_valid(win) then
			vim.api.nvim_win_close(win, true)
		end
		if vim.api.nvim_win_is_valid(origin) then
			vim.api.nvim_set_current_win(origin)
		end
		on_done(text ~= "" and text or nil)
	end
	local function newline()
		local row, col = unpack(vim.api.nvim_win_get_cursor(win))
		local line = vim.api.nvim_buf_get_lines(buf, row - 1, row, false)[1]
		vim.api.nvim_buf_set_lines(buf, row - 1, row, false, { line:sub(1, col), line:sub(col + 1) })
		vim.api.nvim_win_set_cursor(win, { row + 1, 0 })
	end
	local function resize()
		local rows = 0
		for _, line in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
			rows = rows + math.max(1, math.ceil(vim.fn.strdisplaywidth(line) / (width - icon_width)))
		end
		if vim.api.nvim_win_is_valid(win) then
			vim.api.nvim_win_set_height(win, math.min(rows, 8))
		end
	end
	for _, mode in ipairs({ "i", "n" }) do
		vim.keymap.set(mode, "<CR>", function() finish(true) end, { buffer = buf, nowait = true })
		vim.keymap.set(mode, "<Esc>", function() finish(false) end, { buffer = buf, nowait = true })
		vim.keymap.set(mode, "<S-CR>", newline, { buffer = buf, nowait = true })
		vim.keymap.set(mode, "<C-j>", newline, { buffer = buf, nowait = true })
	end
	vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI" }, { buffer = buf, callback = resize })
	vim.api.nvim_create_autocmd("WinLeave", { buffer = buf, callback = function() finish(false) end })
	resize()
	vim.cmd(opts.default and "startinsert!" or "startinsert")
end

local function marked_rows(card)
	local ok, pos = pcall(vim.api.nvim_buf_get_extmark_by_id, card.buf, NS, card.range, { details = true })
	if ok and pos[1] then
		return pos[1], pos[3].end_row
	end
end

function K.rows_of(card)
	local first, last = marked_rows(card)
	if first then
		return first, last
	end
	return unpack(card.unloaded_rows or {})
end

local function mark_rows(card, first, last)
	local bottom = vim.api.nvim_buf_line_count(card.buf) - 1
	first, last = math.min(first, bottom), math.min(last, bottom)
	card.range = vim.api.nvim_buf_set_extmark(card.buf, NS, first, 0, {
		id = card.range,
		end_row = last,
		end_col = #vim.api.nvim_buf_get_lines(card.buf, last, last + 1, false)[1],
		end_right_gravity = true,
		line_hl_group = "AskRange",
		number_hl_group = "AskRangeNr",
	})
	return last
end

function K.span(card)
	local first, last = K.rows_of(card)
	if not first then
		return ""
	end
	return first == last and tostring(first + 1) or ("%d-%d"):format(first + 1, last + 1)
end

function K.overlapping(buf, first, last)
	for _, card in ipairs(K.cards) do
		local r1, r2 = K.rows_of(card)
		if card.buf == buf and r1 and r1 <= last - 1 and first - 1 <= r2 then
			return card
		end
	end
end

local function scroll_to_fit(origin, last, below, rows)
	vim.api.nvim_win_call(origin, function()
		local shown = vim.fn.screenpos(origin, last + 1, 1).row
		if shown == 0 then
			return
		end
		local above = shown - vim.fn.win_screenpos(origin)[1]
		local overflow = above + below + rows - vim.api.nvim_win_get_height(origin)
		local scroll = math.min(overflow, above)
		if scroll > 0 then
			vim.cmd(("normal! %d\5"):format(scroll))
		end
	end)
end

local function place(card, fit)
	local win = card.win
	local first, last = K.rows_of(card)
	if not (win and vim.api.nvim_win_is_valid(win) and last) then
		return
	end
	if vim.api.nvim_buf_is_loaded(card.buf) and not marked_rows(card) then
		last = mark_rows(card, first, last)
	end
	local origin = vim.fn.bufwinid(card.buf)
	vim.api.nvim_win_set_config(win, { hide = card.editing == true or origin == -1 })
	if origin == -1 then
		return
	end
	local info = vim.fn.getwininfo(origin)[1]
	local width = math.max(20, math.min(100, info.width - info.textoff - 2 * (MARGIN + 1) - 2))
	local cap = math.max(2, math.min(math.floor(vim.o.lines / 2), info.height - 8))
	vim.api.nvim_win_set_config(win, { width = width - PAD })
	local body = card.minimal and card.minimal(card) and 1 or vim.api.nvim_win_text_height(win, {}).all
	local height = math.min(1 + body, cap)
	local line = vim.api.nvim_win_text_height(origin, { start_row = last, end_row = last })
	local below = line.all - line.fill
	vim.api.nvim_win_set_config(win, {
		relative = "win", win = origin, bufpos = { last, 0 }, row = below + MARGIN, col = MARGIN + 1,
		width = width, height = height,
	})
	card.origin = origin
	vim.wo[win].winbar = card.heading(card)
	local rows = height + 2 + 2 * MARGIN
	card.space = vim.api.nvim_buf_set_extmark(card.buf, NS, last, 0, {
		id = card.space, virt_lines = vim.fn["repeat"]({ { { " " } } }, rows),
	})
	if fit then
		scroll_to_fit(origin, last, below, rows)
	end
end

function K.layout(card, fit)
	place(card, fit)
	for _, other in ipairs(K.cards) do
		if other ~= card and other.buf == card.buf then
			place(other, false)
		end
	end
end

function K.hide(card, hidden)
	card.editing = hidden
	place(card, false)
end

function K.close(card)
	if card.dead then
		return
	end
	card.dead = true
	if card.on_close then
		card.on_close(card)
	end
	if card.win and vim.api.nvim_win_is_valid(card.win) then
		vim.api.nvim_win_close(card.win, true)
	end
	if vim.api.nvim_buf_is_valid(card.buf) then
		pcall(vim.api.nvim_buf_del_extmark, card.buf, NS, card.range)
		pcall(vim.api.nvim_buf_del_extmark, card.buf, NS, card.space)
	end
	K.cards = vim.tbl_filter(function(c)
		return c ~= card
	end, K.cards)
end

local function open_window(card)
	local win = vim.api.nvim_open_win(card.body, false, {
		relative = "editor", row = 1, col = 2, width = 40, height = 1, style = "minimal", border = "rounded",
	})
	card.win = win
	vim.wo[win].wrap = true
	vim.wo[win].conceallevel = 2
	vim.wo[win].concealcursor = "nvic"
	vim.wo[win].statuscolumn = "%#AskBody# "
	vim.wo[win].winhighlight = WINHIGHLIGHT
	vim.api.nvim_create_autocmd("WinClosed", {
		pattern = tostring(win),
		once = true,
		callback = function()
			local closed_inside = vim.api.nvim_get_current_win() == win
			vim.schedule(function()
				if closed_inside and card.origin and vim.api.nvim_win_is_valid(card.origin) then
					K.close(card)
				elseif K.alive(card) then
					open_window(card)
					place(card, false)
				end
			end)
		end,
	})
end

function K.open(card, first, last)
	local buf = card.buf
	mark_rows(card, first - 1, last - 1)
	table.insert(K.cards, card)
	vim.api.nvim_create_autocmd("BufUnload", { buffer = buf, callback = function() card.unloaded_rows = { K.rows_of(card) } end })
	vim.api.nvim_create_autocmd("BufWipeout", { buffer = buf, once = true, callback = function() K.close(card) end })

	local body = vim.api.nvim_create_buf(false, true)
	vim.bo[body].filetype = "markdown"
	vim.bo[body].modifiable = false
	vim.b[body].ask_card = true
	card.body = body
	for _, key in ipairs({ "x", "q" }) do
		vim.keymap.set("n", key, function() K.close(card) end, { buffer = body, nowait = true, desc = "[Ask] カードを消す" })
	end
	if card.keys then
		card.keys(body)
	end
	vim.api.nvim_create_autocmd({ "WinEnter", "WinLeave" }, {
		buffer = body,
		callback = function(ev)
			if vim.api.nvim_win_is_valid(card.win) then
				vim.wo[card.win].winhighlight = WINHIGHLIGHT .. (ev.event == "WinEnter" and ",FloatBorder:AskBorderFocus" or "")
			end
		end,
	})
	open_window(card)
	K.layout(card, true)
end

function K.leave(mode, buf)
	if not vim.b[buf].ask_card then
		return false
	end
	if mode == "x" then
		vim.cmd("normal! \27")
	end
	for _, card in ipairs(K.cards) do
		local origin = vim.fn.bufwinid(card.buf)
		if card.body == buf and origin ~= -1 then
			vim.api.nvim_set_current_win(origin)
		end
	end
	return true
end

local function mark_code_blocks(buf, lines, offset)
	local open
	for i, l in ipairs(lines) do
		if l:match("^%s*```") then
			if open then
				for row = offset + open, offset + i - 1 do
					vim.api.nvim_buf_set_extmark(buf, NS, row, 0, { line_hl_group = "AskCode" })
				end
				open = nil
			else
				open = i - 1
			end
		end
	end
end

function K.set_body(card, lines, marks, blocks)
	vim.api.nvim_buf_clear_namespace(card.body, NS, 0, -1)
	vim.bo[card.body].modifiable = true
	vim.api.nvim_buf_set_lines(card.body, 0, -1, false, lines)
	vim.bo[card.body].modifiable = false
	pcall(vim.treesitter.start, card.body, "markdown")
	for _, m in ipairs(marks or {}) do
		vim.api.nvim_buf_set_extmark(card.body, NS, m[1], 0, { line_hl_group = m[2] })
	end
	for _, block in ipairs(blocks or {}) do
		mark_code_blocks(card.body, block[2], block[1])
	end
end

local ready = false
function K.setup()
	define_highlights()
	if ready then
		return
	end
	ready = true
	local group = vim.api.nvim_create_augroup("ask", {})
	vim.api.nvim_create_autocmd("ColorScheme", { group = group, callback = define_highlights })
	local function place_all()
		for _, card in ipairs(K.cards) do
			place(card, false)
		end
	end
	vim.api.nvim_create_autocmd({ "VimResized", "WinResized" }, { group = group, callback = place_all })
	vim.api.nvim_create_autocmd({ "BufEnter", "BufWinEnter", "BufWinLeave", "TabEnter" }, {
		group = group,
		callback = function() vim.schedule(place_all) end,
	})
end

return K
