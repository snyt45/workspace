-- 選んだ行について別の Claude（claude -p）に聞き、答えを行の下のカードに出す。カードの中で i は続けて頼む、a は Claude Code へ送る（キーは M.setup と cheatsheet）。
local M = {}

M.timeout_ms = 120000

local K = require("features.card")
local T = require("features.terminal")
local Target = require("features.target")
local CUT = 60000

local HOW = "日本語で、短く答える（15行以内が目安）。何も変更しない。必要なら、このリポジトリのコードを読んでよい。Markdown で書く。"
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
local AGENT_PROMPT = "❯ "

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
	K.set_body(entry, lines, marks, blocks)
end

local function redraw_card(entry, scroll_to_latest)
	render(entry)
	K.layout(entry, true)
	local overflows = vim.api.nvim_win_text_height(entry.win, {}).all > vim.api.nvim_win_get_height(entry.win) - 1
	local top = overflows and scroll_to_latest and entry.latest + 1 or 1
	vim.api.nvim_win_set_cursor(entry.win, { top, 0 })
	vim.api.nvim_win_call(entry.win, function()
		vim.fn.winrestview({ topline = top })
	end)
	vim.defer_fn(function()
		if not entry.dead then
			K.layout(entry, false)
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

local function follow_up(entry)
	if entry.state ~= "answered" and not (entry.state == "failed" and entry.session) then
		return
	end
	K.input({ prompt = PROMPT }, function(instruction)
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

local function to_agent(entry)
	K.input({ prompt = AGENT_PROMPT }, function(instruction)
		instruction = instruction and vim.trim(instruction) or ""
		if instruction == "" or entry.dead then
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
				if not entry.dead then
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
		buf = buf, kind = "ask", title = title, state = "asking", frame = 1, root = root, turns = {},
		file = Target.path(root, rel),
		heading = heading,
		minimal = function(e)
			return e.state == "asking"
		end,
		keys = function(body)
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
			vim.notify("a card is already here", vim.log.levels.WARN)
		end
		return
	end
	if not with_question then
		return ask(buf, first, last, EXPLAIN)
	end
	K.input({ prompt = PROMPT }, function(question)
		question = question and vim.trim(question) or ""
		if question ~= "" then
			ask(buf, first, last, "次の行について、質問に答えてください。\n質問: " .. question, question)
		end
	end)
end

function M.setup()
	K.setup()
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
