-- 選んだ行について別の Claude（claude -p）に聞き、答えを行の下のカードに出す。カードの中で i は続けて頼む、a は Claude Code へ送る（キーは M.setup と cheatsheet）。
local M = {}

M.timeout_ms = 120000

local K = require("features.card")
local T = require("features.terminal")
local Target = require("features.target")
local CUT = 60000

local HOW = "日本語の Markdown で、聞かれたことだけに答える。答えはエディタの小さなカードで読む。何も変更しない。必要なら、このリポジトリのコードを読んでよい。"
local EXPLAIN = "次の行を説明してください。何をしていて、なぜこう書かれているか。"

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

local FRAMES = { "⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏" }
local PROMPT = "✦ "
local OPENED, CLOSED = "▾ ", "▸ "
local UNDER_QUESTION = (" "):rep(vim.fn.strdisplaywidth(OPENED .. PROMPT))

local function heading(entry)
	local right = entry.state == "asking" and ("%#AskSpin#" .. FRAMES[entry.frame] .. " ") or "%#AskHint#x "
	local title = entry.title and ("%#AskHeadMeta#  %<" .. (entry.title:gsub("%%", "%%%%"):gsub("%s*\n%s*", " ")) .. " ") or ""
	return table.concat({ "%#AskHead# ↗ ASIDE", "%#AskHint#  " .. K.span(entry), title, "%=", right })
end

local function stop_spinner(entry)
	if entry.timer then
		entry.timer:stop()
		entry.timer:close()
		entry.timer = nil
	end
end

local function start_spinner(entry)
	entry.timer = vim.uv.new_timer()
	entry.timer:start(90, 90, vim.schedule_wrap(function()
		if not K.alive(entry) or entry.state ~= "asking" or not (entry.win and vim.api.nvim_win_is_valid(entry.win)) then
			return
		end
		entry.frame = entry.frame % #FRAMES + 1
		vim.wo[entry.win].winbar = heading(entry)
	end))
end

local function render(entry)
	local lines, marks, blocks = {}, {}, {}
	entry.questions = {}
	local function add(text, group)
		lines[#lines + 1] = text
		if group then
			marks[#marks + 1] = { #lines - 1, group }
		end
	end
	local function add_question(turn)
		local asked = vim.split(turn.question, "\n", { plain = true })
		if not turn.open and #asked > 1 then
			asked = { asked[1] .. " …" }
		end
		local row = #lines + 1
		for i, line in ipairs(asked) do
			add((i == 1 and (turn.open and OPENED or CLOSED) .. PROMPT or UNDER_QUESTION) .. line, "AskUser")
			entry.questions[#lines] = { turn = turn, row = row }
		end
	end
	for i, turn in ipairs(entry.turns) do
		if i > 1 and entry.turns[i - 1].open then
			add("")
		end
		entry.latest = #lines
		if #entry.turns > 1 then
			add_question(turn)
		end
		if turn.open and #turn.text > 0 then
			blocks[#blocks + 1] = { #lines, turn.text }
			vim.list_extend(lines, turn.text)
		end
	end
	if entry.notice then
		if #lines > 0 then
			add("")
		end
		add(entry.notice, "AskBad")
	end
	K.set_body(entry, lines, marks, blocks)
end

local function redraw_card(entry, show)
	render(entry)
	K.layout(entry, true)
	local overflows = vim.api.nvim_win_text_height(entry.win, {}).all > vim.api.nvim_win_get_height(entry.win) - 1
	local row = type(show) == "number" and show or (show == "latest" and overflows and entry.latest + 1) or 1
	vim.api.nvim_win_set_cursor(entry.win, { row, 0 })
	vim.api.nvim_win_call(entry.win, function()
		vim.fn.winrestview({ topline = overflows and row or 1 })
	end)
	vim.defer_fn(function()
		if K.alive(entry) then
			K.layout(entry, false)
		end
	end, 50)
end

local function toggle(entry)
	local at = entry.questions and entry.questions[vim.api.nvim_win_get_cursor(entry.win)[1]]
	if at then
		at.turn.open = not at.turn.open
		redraw_card(entry, at.row)
	end
end

local function finish_card(entry, lines)
	stop_spinner(entry)
	entry.turns[#entry.turns].text = lines
	entry.notice, entry.state = nil, "answered"
	redraw_card(entry, "latest")
end

local function fail_card(entry, reason)
	stop_spinner(entry)
	entry.notice, entry.state = reason, "failed"
	redraw_card(entry, "latest")
end

local function notice(entry, reason)
	entry.notice = reason
	redraw_card(entry)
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
			if not K.alive(entry) then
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

local function follow_up(entry)
	if entry.state ~= "answered" and not (entry.state == "failed" and entry.session) then
		return
	end
	K.input({ prompt = PROMPT }, function(instruction)
		if not instruction or not K.alive(entry) then
			return
		end
		entry.turns[#entry.turns].open = false
		table.insert(entry.turns, { question = instruction, text = {}, open = true })
		entry.notice, entry.state = nil, "asking"
		start_spinner(entry)
		redraw_card(entry, "latest")
		send(entry, instruction)
	end)
end

local function to_agent(entry)
	K.input({ prompt = K.AGENT_PROMPT }, function(instruction)
		if not instruction or not K.alive(entry) then
			return
		end
		local first, last = K.rows_of(entry)
		if not (entry.file and first) then
			return notice(entry, "no file to reference")
		end
		T.deliver({
			submit = true,
			build = function(agent)
				return Target.reference(entry.file, agent.cwd or "", first + 1, last + 1) .. " " .. instruction
			end,
			on_error = function(message)
				if K.alive(entry) then
					notice(entry, message)
				end
			end,
			on_sent = function(agent)
				vim.notify("↗ sent to " .. agent.address)
			end,
		})
	end)
end

local function ask(buf, first, last, task, title)
	local root, rel, rev = Target.where(buf)
	local text = table.concat(vim.api.nvim_buf_get_lines(buf, first - 1, last, false), "\n")
	local entry
	entry = {
		buf = buf, kind = "ask", title = title, state = "asking", frame = 1, root = root,
		turns = { { question = title or "この行の説明", text = {}, open = true } },
		file = Target.file_of(buf),
		heading = heading,
		minimal = function(e)
			return e.state == "asking" and #e.turns == 1
		end,
		keys = function(body)
			vim.keymap.set("n", "<CR>", function() toggle(entry) end, { buffer = body, nowait = true, desc = "[Ask] 質問を開け閉めする" })
			vim.keymap.set("n", "i", function() follow_up(entry) end, { buffer = body, nowait = true, desc = "[Ask] 続けて頼む" })
			vim.keymap.set("n", "a", function() to_agent(entry) end, { buffer = body, nowait = true, desc = "[Ask] エージェントに送る" })
		end,
		on_close = function(card)
			stop_spinner(card)
			if card.job then
				pcall(card.job.kill, card.job, 15)
			end
		end,
	}
	K.open(entry, first, last)
	if vim.fn.executable("claude") == 0 then
		return fail_card(entry, "claude not found")
	end
	start_spinner(entry)
	send(entry, prompt_for(task, rel, rev, first, last, text))
end

local function start(mode, with_question)
	local buf = vim.api.nvim_get_current_buf()
	if K.leave(mode, buf) then
		return
	end
	local first, last = Target.range_here(mode)
	local here = K.overlapping(buf, first, last)
	if here then
		if here.kind == "ask" then
			vim.api.nvim_set_current_win(here.win)
		else
			K.warn("a card is already here")
		end
		return
	end
	if not with_question then
		return ask(buf, first, last, EXPLAIN)
	end
	K.input({ prompt = PROMPT }, function(question)
		if question then
			ask(buf, first, last, "次の行について、質問に答えてください。\n質問: " .. question, question)
		end
	end)
end

function M.setup()
	K.setup()
	for _, mode in ipairs({ "n", "x" }) do
		vim.keymap.set(mode, "<leader>k", function()
			start(mode, false)
		end, { desc = "[Ask] 別の Claude に説明してもらう（" .. K.SCOPE[mode] .. "）" })
		vim.keymap.set(mode, "<leader>K", function()
			start(mode, true)
		end, { desc = "[Ask] 別の Claude に質問する（" .. K.SCOPE[mode] .. "）" })
	end
end

return M
