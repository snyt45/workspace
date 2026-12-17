-- 選んだ行について、別の Claude（claude -p）にさっと聞き、答えをその場の浮いた窓に出す。
-- ,k: すぐに説明を頼む。,K: 質問を1行打ってから聞く（n は今の行、x は選んだ行）。
-- 聞くとすぐ、聞いた行の下に helm の ASIDE と同じ形のカードが開く（待つ間は見出しと回る印だけ、答えが届くと伸びる）。
-- 聞いた行は薄い背景と行番号で分かる。下のコードは押し下がって隠れず、カーソルは奪わない。
-- 答えのある行でもう一度 ,k か ,K を打つと、そのカードに入る（スクロール・コピー）。カードの中では、x か q で答えと印が消え、
-- 入力欄は小さな浮き窓（Enter で送る、Shift+Enter か Ctrl+J で改行、Esc で取り消し）。
-- i で同じ会話の続きを頼める（最初の claude の session_id を --resume で送り、指示と答えがカードに積まれる）。
-- a で、同じタブの Claude Code の端末へ、聞いた行の参照と指示を hc send で送る（カードの答えは送らない）。
local M = {}

M.timeout_ms = 120000

local NS = vim.api.nvim_create_namespace("ask")
local CUT = 60000

local HOW = "日本語で、短く答える（15行以内が目安）。何も変更しない。必要なら、このリポジトリのコードを読んでよい。Markdown で書く。"
local EXPLAIN = "次の行を説明してください。何をしていて、なぜこう書かれているか。"

local entries = {}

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

local function where(buf)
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

local function prompt_for(task, rel, rev, first, last, text)
	if #text > CUT then
		text = text:sub(1, CUT) .. "\n...（ここで切った）"
	end
	local range = first == last and tostring(first) or (first .. "-" .. last)
	local target = ("ファイル: %s（行 %s）"):format(rel, range)
	if rev then
		target = target .. ("\nこの行は、今のファイルではなく、版 %s の中身（今のファイルと違うことがある）"):format(rev)
	end
	return table.concat({ task, HOW, "# 対象", target, "```", text, "```" }, "\n\n")
end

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

local WINHIGHLIGHT = "Normal:AskBody,NormalNC:AskBody,NormalFloat:AskBody,EndOfBuffer:AskBody,WinBar:AskHead,WinBarNC:AskHead,FloatBorder:AskBorder"
local FRAMES = { "⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏" }
local MARGIN = 1
local PAD = 1
local PROMPT = "✦ "
local AGENT_PROMPT = "❯ "

local function rows_of(entry)
	local ok, pos = pcall(vim.api.nvim_buf_get_extmark_by_id, entry.buf, NS, entry.range, { details = true })
	if ok and pos[1] then
		return pos[1], pos[3].end_row
	end
end

local function heading(entry)
	local first, last = rows_of(entry)
	local range = ""
	if first then
		range = first == last and tostring(first + 1) or ("%d-%d"):format(first + 1, last + 1)
	end
	local right = entry.state == "asking" and ("%#AskSpin#" .. FRAMES[entry.frame] .. " ") or "%#AskHint#x "
	local title = entry.title and ("%#AskHeadMeta#  %<" .. (entry.title:gsub("%%", "%%%%"):gsub("%s*\n%s*", " ")) .. " ") or ""
	return table.concat({ "%#AskHead# ↗ ASIDE", "%#AskHint#  " .. range, title, "%=", right })
end

local function stop_spinner(entry)
	if entry.timer then
		entry.timer:stop()
		entry.timer:close()
		entry.timer = nil
	end
end

local function clear(entry)
	entry.dead = true
	stop_spinner(entry)
	if entry.job then
		pcall(entry.job.kill, entry.job, 15)
	end
	if entry.win and vim.api.nvim_win_is_valid(entry.win) then
		vim.api.nvim_win_close(entry.win, true)
	end
	if vim.api.nvim_buf_is_valid(entry.buf) then
		pcall(vim.api.nvim_buf_del_extmark, entry.buf, NS, entry.range)
		pcall(vim.api.nvim_buf_del_extmark, entry.buf, NS, entry.space)
	end
	entries = vim.tbl_filter(function(e)
		return e ~= entry
	end, entries)
end

local function overlapping(buf, first, last)
	for _, e in ipairs(entries) do
		local r1, r2 = rows_of(e)
		if e.buf == buf and r1 and r1 <= last - 1 and first - 1 <= r2 then
			return e
		end
	end
end

-- カードが下のコードに重ならないよう、カードの高さぶんの空の行を聞いた行の下に空ける。下に入りきらなければ画面を送る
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

local function layout(entry, fit, alone)
	local win = entry.win
	local _, last = rows_of(entry)
	local origin = vim.fn.bufwinid(entry.buf)
	if not (win and vim.api.nvim_win_is_valid(win) and last and origin ~= -1) then
		return
	end
	local info = vim.fn.getwininfo(origin)[1]
	local width = math.max(20, math.min(100, info.width - info.textoff - 2 * (MARGIN + 1) - 2))
	local cap = math.max(2, math.min(math.floor(vim.o.lines / 2), info.height - 8))
	vim.api.nvim_win_set_config(win, { width = width - PAD })
	local body = entry.state == "asking" and 1 or vim.api.nvim_win_text_height(win, {}).all
	local height = math.min(1 + body, cap)
	local line = vim.api.nvim_win_text_height(origin, { start_row = last, end_row = last })
	local below = line.all - line.fill
	vim.api.nvim_win_set_config(win, {
		relative = "win", win = origin, bufpos = { last, 0 }, row = below + MARGIN, col = MARGIN + 1,
		width = width, height = height,
	})
	vim.wo[win].winbar = heading(entry)
	local rows = height + 2 + 2 * MARGIN
	entry.space = vim.api.nvim_buf_set_extmark(entry.buf, NS, last, 0, {
		id = entry.space, virt_lines = vim.fn["repeat"]({ { { " " } } }, rows),
	})
	if fit then
		scroll_to_fit(origin, last, below, rows)
	end
	if not alone then
		for _, other in ipairs(entries) do
			if other ~= entry and other.buf == entry.buf then
				layout(other, false, true)
			end
		end
	end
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

local function input(opts, on_done)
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
	vim.cmd("startinsert")
end

M.input = input

local follow_up, to_agent

local function open_card(entry)
	local buf = vim.api.nvim_create_buf(false, true)
	vim.bo[buf].filetype = "markdown"
	vim.bo[buf].modifiable = false
	vim.b[buf].ask_card = true
	entry.card = buf
	entry.win = vim.api.nvim_open_win(buf, false, {
		relative = "editor", row = 1, col = 2, width = 40, height = 1, style = "minimal", border = "rounded", focusable = true,
	})
	local win = entry.win
	vim.wo[win].wrap = true
	vim.wo[win].conceallevel = 2
	vim.wo[win].concealcursor = "nvic"
	vim.wo[win].statuscolumn = "%#AskBody# "
	vim.wo[win].winhighlight = WINHIGHLIGHT
	for _, key in ipairs({ "x", "q" }) do
		vim.keymap.set("n", key, function()
			clear(entry)
		end, { buffer = buf, nowait = true, desc = "[Ask] 答えを消す" })
	end
	vim.keymap.set("n", "i", function()
		follow_up(entry)
	end, { buffer = buf, nowait = true, desc = "[Ask] 続けて頼む" })
	vim.keymap.set("n", "a", function()
		to_agent(entry)
	end, { buffer = buf, nowait = true, desc = "[Ask] エージェントに送る" })
	vim.api.nvim_create_autocmd({ "WinEnter", "WinLeave" }, {
		buffer = buf,
		callback = function(ev)
			if vim.api.nvim_win_is_valid(win) then
				vim.wo[win].winhighlight = WINHIGHLIGHT .. (ev.event == "WinEnter" and ",FloatBorder:AskBorderFocus" or "")
			end
		end,
	})
	vim.api.nvim_create_autocmd("WinClosed", {
		pattern = tostring(win),
		once = true,
		callback = function()
			vim.schedule(function()
				if not entry.dead then
					clear(entry)
				end
			end)
		end,
	})
	layout(entry, true)
end

local function start_spinner(entry)
	entry.timer = vim.uv.new_timer()
	entry.timer:start(90, 90, vim.schedule_wrap(function()
		if entry.dead or entry.state ~= "asking" or not (entry.win and vim.api.nvim_win_is_valid(entry.win)) then
			return
		end
		entry.frame = entry.frame % #FRAMES + 1
		vim.wo[entry.win].winbar = heading(entry)
	end))
end

local function render(entry)
	local lines, marks, blocks = {}, {}, {}
	local function add(text, group)
		lines[#lines + 1] = text
		if group then
			marks[#marks + 1] = { #lines - 1, group }
		end
	end
	local function add_instruction(text)
		for i, line in ipairs(vim.split(text, "\n", { plain = true })) do
			add((i == 1 and PROMPT or "  ") .. line, "AskUser")
		end
	end
	local function gap()
		if #lines > 0 then
			add("")
		end
	end
	for _, turn in ipairs(entry.turns) do
		gap()
		entry.latest = #lines
		if turn.instruction then
			add_instruction(turn.instruction)
		end
		if #turn.text > 0 then
			blocks[#blocks + 1] = { #lines, turn.text }
			vim.list_extend(lines, turn.text)
		end
	end
	if entry.pending then
		gap()
		entry.latest = #lines
		add_instruction(entry.pending)
	end
	if entry.notice then
		gap()
		add(entry.notice, "AskBad")
	end
	vim.api.nvim_buf_clear_namespace(entry.card, NS, 0, -1)
	vim.bo[entry.card].modifiable = true
	vim.api.nvim_buf_set_lines(entry.card, 0, -1, false, lines)
	vim.bo[entry.card].modifiable = false
	pcall(vim.treesitter.start, entry.card, "markdown")
	for _, m in ipairs(marks) do
		vim.api.nvim_buf_set_extmark(entry.card, NS, m[1], 0, { line_hl_group = m[2] })
	end
	for _, block in ipairs(blocks) do
		mark_code_blocks(entry.card, block[2], block[1])
	end
end

local function redraw_card(entry, scroll_to_latest)
	render(entry)
	layout(entry, true)
	local overflows = vim.api.nvim_win_text_height(entry.win, {}).all > vim.api.nvim_win_get_height(entry.win) - 1
	local top = overflows and scroll_to_latest and entry.latest + 1 or 1
	vim.api.nvim_win_set_cursor(entry.win, { top, 0 })
	vim.api.nvim_win_call(entry.win, function()
		vim.fn.winrestview({ topline = top })
	end)
	vim.defer_fn(function()
		if not entry.dead then
			layout(entry, false)
		end
	end, 50)
end

local function finish_card(entry, lines)
	stop_spinner(entry)
	table.insert(entry.turns, { instruction = entry.pending, text = lines })
	entry.pending, entry.notice, entry.state = nil, nil, "answered"
	redraw_card(entry, true)
end

local function fail_card(entry, reason)
	stop_spinner(entry)
	if entry.pending then
		table.insert(entry.turns, { instruction = entry.pending, text = {} })
	end
	entry.pending, entry.notice, entry.state = nil, reason, "failed"
	redraw_card(entry, true)
end

local function notice(entry, reason)
	entry.notice = reason
	redraw_card(entry, false)
end

local function reply_of(result)
	if result.code == 124 then
		return nil, ("timed out after %ds"):format(math.ceil(M.timeout_ms / 1000))
	end
	local ok, said = pcall(vim.json.decode, result.stdout or "")
	if not ok or type(said) ~= "table" then
		said = { is_error = true, result = result.stderr ~= "" and result.stderr or result.stdout }
	end
	if result.code ~= 0 or said.is_error then
		local reason = vim.trim(tostring(said.result or ""))
		return nil, "claude failed: " .. (vim.split(reason, "\n")[1] or "")
	end
	return said.result or "", said.session_id
end

local COMMAND = {
	"claude", "-p", "--safe-mode", "--strict-mcp-config",
	"--model", "sonnet", "--effort", "low",
	"--disallowedTools", "Edit,Write,NotebookEdit,Bash", "--output-format", "json",
}

local function send(entry, prompt)
	local command = vim.list_extend({}, COMMAND)
	if entry.session then
		vim.list_extend(command, { "--resume", entry.session })
	end
	local ok, job = pcall(vim.system, command, {
		cwd = entry.root, stdin = prompt, text = true, timeout = M.timeout_ms,
	}, function(result)
		vim.schedule(function()
			entry.job = nil
			if entry.dead then
				return
			end
			local answer, session = reply_of(result)
			if answer then
				entry.session = session or entry.session
				finish_card(entry, vim.split(vim.trim(answer), "\n", { plain = true }))
			else
				fail_card(entry, session)
			end
		end)
	end)
	if ok then
		entry.job = job
	else
		fail_card(entry, "could not start claude: " .. tostring(job))
	end
end

function follow_up(entry)
	if entry.state ~= "answered" and not (entry.state == "failed" and entry.session) then
		return
	end
	M.input({ prompt = PROMPT }, function(instruction)
		instruction = instruction and vim.trim(instruction) or ""
		if instruction == "" or entry.dead then
			return
		end
		entry.pending, entry.notice, entry.state = instruction, nil, "asking"
		start_spinner(entry)
		redraw_card(entry, true)
		send(entry, instruction)
	end)
end

local function hc(args, on_done)
	local ok, err = pcall(vim.system, vim.list_extend({ "hc" }, args), { text = true, timeout = 10000 }, function(r)
		vim.schedule(function()
			on_done(r)
		end)
	end)
	if not ok then
		on_done({ code = 127, stdout = "", stderr = tostring(err) })
	end
end

local function first_line(text)
	return vim.split(vim.trim(tostring(text)), "\n")[1]
end

local function reference(file, cwd, first, last)
	local path = vim.fs.relpath(cwd, file) or file
	return first == last and ("%s:%d"):format(path, first) or ("%s:%d-%d"):format(path, first, last)
end

function to_agent(entry)
	M.input({ prompt = AGENT_PROMPT }, function(instruction)
		instruction = instruction and vim.trim(instruction) or ""
		if instruction == "" or entry.dead then
			return
		end
		local first, last = rows_of(entry)
		local terminal = vim.env.HC_TERMINAL_ID
		if not (entry.file and first) then
			return notice(entry, "no file to reference")
		elseif not terminal or terminal == "" then
			return notice(entry, "not in an hc terminal")
		end
		local function send_to(agent)
			local text = reference(entry.file, agent.cwd or "", first + 1, last + 1) .. " " .. instruction
			hc({ "send", agent.address, text }, function(r)
				if entry.dead then
					return
				elseif r.code == 0 then
					vim.notify("↗ sent to " .. agent.address)
				else
					notice(entry, "send failed: " .. first_line(r.stderr ~= "" and r.stderr or r.stdout))
				end
			end)
		end
		hc({ "get", terminal, "--json" }, function(got)
			local ok, info = pcall(vim.json.decode, got.stdout or "")
			local tab = got.code == 0 and ok and type(info) == "table" and (info.labels or {})["herdr.tab"]
			if entry.dead then
				return
			elseif not tab then
				return notice(entry, "no tab for this terminal")
			end
			hc({ "ls", "--json", "--label", "herdr.tab=" .. tab }, function(listed)
				local decoded, data = pcall(vim.json.decode, listed.stdout or "")
				if entry.dead then
					return
				elseif listed.code ~= 0 or not decoded or type(data) ~= "table" then
					return notice(entry, "hc ls failed: " .. first_line(listed.stderr))
				end
				local agents = vim.tbl_filter(function(t)
					return t.agent == "claude-code" and t.state == "live"
				end, data.terminals or {})
				if #agents == 0 then
					notice(entry, "no agent in this tab")
				elseif #agents == 1 then
					send_to(agents[1])
				else
					vim.ui.select(agents, {
						prompt = "❯",
						format_item = function(t)
							return ("%s  %s"):format(t.address, t.where or "")
						end,
					}, function(agent)
						if agent and not entry.dead then
							send_to(agent)
						end
					end)
				end
			end)
		end)
	end)
end

local function ask(buf, first, last, task, title)
	local root, rel, rev = where(buf)
	local text = table.concat(vim.api.nvim_buf_get_lines(buf, first - 1, last, false), "\n")
	local entry = { buf = buf, title = title, state = "asking", frame = 1, root = root, turns = {},
		file = rel ~= "(名前なし)" and (root .. "/" .. rel) or nil }
	entry.range = vim.api.nvim_buf_set_extmark(buf, NS, first - 1, 0, {
		end_row = last - 1,
		end_col = #(vim.api.nvim_buf_get_lines(buf, last - 1, last, false)[1] or ""),
		end_right_gravity = true,
		line_hl_group = "AskRange",
		number_hl_group = "AskRangeNr",
	})
	table.insert(entries, entry)
	vim.api.nvim_create_autocmd("BufWipeout", {
		buffer = buf,
		once = true,
		callback = function()
			if not entry.dead then
				clear(entry)
			end
		end,
	})
	open_card(entry)
	if vim.fn.executable("claude") == 0 then
		return fail_card(entry, "claude not found")
	end
	start_spinner(entry)
	send(entry, prompt_for(task, rel, rev, first, last, text))
end

local function range_here(mode)
	if mode ~= "x" then
		local l = vim.fn.line(".")
		return l, l
	end
	local a, b = vim.fn.line("v"), vim.fn.line(".")
	vim.cmd("normal! \27")
	return math.min(a, b), math.max(a, b)
end

local function revisit(buf, first, last)
	local entry = overlapping(buf, first, last)
	if not entry then
		return false
	end
	vim.api.nvim_set_current_win(entry.win)
	return true
end

local function leave_card(mode, buf)
	if not vim.b[buf].ask_card then
		return false
	end
	if mode == "x" then
		vim.cmd("normal! \27")
	end
	for _, e in ipairs(entries) do
		local origin = vim.fn.bufwinid(e.buf)
		if e.card == buf and origin ~= -1 then
			vim.api.nvim_set_current_win(origin)
		end
	end
	return true
end

local function start(mode, with_question)
	local buf = vim.api.nvim_get_current_buf()
	if leave_card(mode, buf) then
		return
	end
	local first, last = range_here(mode)
	if revisit(buf, first, last) then
		return
	end
	if not with_question then
		return ask(buf, first, last, EXPLAIN)
	end
	M.input({ prompt = PROMPT }, function(question)
		question = question and vim.trim(question) or ""
		if question ~= "" then
			ask(buf, first, last, "次の行について、質問に答えてください。\n質問: " .. question, question)
		end
	end)
end

function M.setup()
	define_highlights()
	vim.api.nvim_create_autocmd("ColorScheme", { group = vim.api.nvim_create_augroup("ask", {}), callback = define_highlights })
	vim.api.nvim_create_autocmd({ "VimResized", "WinResized" }, {
		group = "ask",
		callback = function()
			for _, entry in ipairs(entries) do
				layout(entry, false)
			end
		end,
	})
	local scope = { n = "今の行", x = "選んだ行" }
	for _, mode in ipairs({ "n", "x" }) do
		vim.keymap.set(mode, "<leader>k", function()
			start(mode, false)
		end, { desc = "[Ask] 別の Claude に説明してもらう（" .. scope[mode] .. "）" })
		vim.keymap.set(mode, "<leader>K", function()
			start(mode, true)
		end, { desc = "[Ask] 別の Claude に質問する（" .. scope[mode] .. "）" })
	end
end

return M
