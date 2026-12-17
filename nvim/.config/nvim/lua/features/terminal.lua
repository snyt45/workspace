-- 同じタブの Claude Code の端末を探し、hc で文を送る。
-- 理由: hc send は必ず Enter を押し、入力欄に下書きがあると最大60秒待つ。貼るのも送るのも hc connect の terminal.attach で書く（herdr-nvim の hc.lua と同じ手順）。
local T = {}

local function first_line(text)
	return vim.split(vim.trim(tostring(text)), "\n")[1]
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

function T.find_agent(on_found)
	local terminal = vim.env.HC_TERMINAL_ID
	if not terminal or terminal == "" then
		return on_found("not in an hc terminal")
	end
	hc({ "get", terminal, "--json" }, function(got)
		local ok, info = pcall(vim.json.decode, got.stdout or "")
		local tab = got.code == 0 and ok and type(info) == "table" and (info.labels or {})["herdr.tab"]
		if not tab then
			return on_found("no tab for this terminal")
		end
		hc({ "ls", "--json", "--label", "herdr.tab=" .. tab }, function(listed)
			local decoded, data = pcall(vim.json.decode, listed.stdout or "")
			if listed.code ~= 0 or not decoded or type(data) ~= "table" then
				return on_found("hc ls failed: " .. first_line(listed.stderr))
			end
			local agents = vim.tbl_filter(function(t)
				return t.agent == "claude-code" and t.state == "live"
			end, data.terminals or {})
			if #agents == 0 then
				on_found("no agent in this tab")
			elseif #agents == 1 then
				on_found(nil, agents[1])
			else
				vim.ui.select(agents, {
					prompt = "❯",
					format_item = function(t)
						return ("%s  %s"):format(t.address, t.where or "")
					end,
				}, function(agent)
					on_found(nil, agent)
				end)
			end
		end)
	end)
end

local DATA, CREDIT, CLOSE = 0, 1, 2

local function u32(n)
	return string.char(n % 256, math.floor(n / 256) % 256, math.floor(n / 65536) % 256, math.floor(n / 16777216) % 256)
end

local function frame(channel, kind, payload)
	return u32(channel) .. string.char(kind) .. u32(#payload) .. payload
end

local function read_frames(buf)
	local frames, i = {}, 1
	local function u32_at(at)
		local a, b, c, d = buf:byte(at, at + 3)
		return a + b * 256 + c * 65536 + d * 16777216
	end
	while #buf - i + 1 >= 9 do
		local len = u32_at(i + 5)
		if #buf - i + 1 < 9 + len then
			break
		end
		table.insert(frames, { channel = u32_at(i), kind = buf:byte(i + 4), payload = buf:sub(i + 9, i + 8 + len) })
		i = i + 9 + len
	end
	return frames, buf:sub(i)
end

local function last_index(text, needle)
	local at, from = nil, 1
	while true do
		local i = text:find(needle, from, true)
		if not i then
			return at
		end
		at, from = i, i + 1
	end
end

local function paste_bytes(text, replay)
	local on, off = last_index(replay, "\27[?2004h"), last_index(replay, "\27[?2004l")
	if on and (not off or on > off) then
		return "\27[200~" .. text:gsub("\27%[201~", "") .. "\27[201~"
	end
	return (text:gsub("\r\n", "\r"):gsub("\n", "\r"))
end

function T.paste(agent, text, submit)
	local got = vim.system({ "hc", "get", agent.address, "--json" }, { text = true }):wait()
	local ok_info, info = pcall(vim.json.decode, got.stdout or "")
	if got.code ~= 0 or not ok_info or type(info) ~= "table" then
		return false, "hc get failed: " .. first_line(got.stderr)
	end

	local buf, hello, frames, exited = "", nil, {}, false
	local ok, proc = pcall(vim.system, { "hc", "connect" }, {
		stdin = true,
		stdout = function(_, data)
			if not data then
				return
			end
			buf = buf .. data
			if not hello then
				local nl = buf:find("\n", 1, true)
				if not nl then
					return
				end
				hello, buf = buf:sub(1, nl - 1), buf:sub(nl + 1)
			end
			local got_frames
			got_frames, buf = read_frames(buf)
			vim.list_extend(frames, got_frames)
		end,
	}, function()
		exited = true
	end)
	if not ok then
		return false, "cannot run hc: " .. tostring(proc)
	end
	local function finish(okay, why)
		pcall(function() proc:write(nil) end)
		if not exited then
			pcall(function() proc:kill(15) end)
		end
		return okay, why
	end
	local function write(data)
		return pcall(function() proc:write(data) end)
	end
	local function wait_for(ms, cond)
		vim.wait(ms, function() return exited or cond() end, 10)
		return cond()
	end

	write(vim.json.encode({ jsonrpc = "2.0", id = 0, method = "hello", params = { framed = true } }) .. "\n")
	if not wait_for(5000, function() return hello ~= nil end) then
		return finish(false, "hc connect: no reply")
	end
	local attach = vim.json.encode({ jsonrpc = "2.0", id = 1, method = "terminal.attach", params = {
		terminal = agent.address, cols = tonumber(info.cols) or 80, rows = tonumber(info.rows) or 24, history = 0 } })
	write(frame(0, DATA, attach))
	local channel, attach_error
	wait_for(5000, function()
		for _, f in ipairs(frames) do
			local decoded, msg = pcall(vim.json.decode, f.payload)
			if f.channel == 0 and decoded and type(msg) == "table" and msg.id == 1 then
				attach_error = msg.error and (msg.error.message or vim.inspect(msg.error))
				channel = type(msg.result) == "table" and msg.result.channel or nil
				return true
			end
		end
		return false
	end)
	if attach_error or not channel then
		return finish(false, "hc attach failed: " .. tostring(attach_error or "no reply"))
	end
	write(frame(channel, CREDIT, u32(1048576)))

	local deadline, seen = vim.uv.now() + 800, -1
	while vim.uv.now() < deadline and not exited do
		vim.wait(150, function() return exited end, 10)
		if #frames == seen then
			break
		end
		seen = #frames
	end
	local replay = {}
	for _, f in ipairs(frames) do
		if f.channel == channel and f.kind == DATA then
			table.insert(replay, f.payload)
		end
	end
	if not write(frame(channel, DATA, paste_bytes(text, table.concat(replay)))) then
		return finish(false, "hc connect: closed")
	end
	if submit then
		vim.wait(150, function() return exited end, 10)
		write(frame(channel, DATA, "\r"))
	end
	write(frame(channel, CLOSE, ""))
	vim.wait(200, function() return exited end, 10)
	return finish(true)
end

function T.deliver(opts)
	T.find_agent(function(err, agent)
		if err then
			return opts.on_error(err)
		elseif not agent then
			return
		end
		local ok, why = T.paste(agent, opts.build(agent), opts.submit)
		if ok then
			opts.on_sent(agent)
		else
			opts.on_error("paste failed: " .. first_line(why or "unknown"))
		end
	end)
end

return T
