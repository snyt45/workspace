-- 同じタブの Claude Code の端末を探し、hc で文を送る。
-- 理由: hc send は必ず Enter を押し、入力欄に下書きがあると最大60秒待つ。貼るのも送るのも hc connect の terminal.attach で書く。
local T = {}

local function first_line(text)
	return vim.split(vim.trim(tostring(text)), "\n")[1]
end

-- hc の結果（stdout の JSON）を表にして返す。失敗は nil と理由
local function json_of(result, what)
	local ok, data = pcall(vim.json.decode, result.stdout or "")
	if result.code ~= 0 or not ok or type(data) ~= "table" then
		return nil, what .. " failed: " .. first_line(result.stderr)
	end
	return data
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

local function find_agent(on_found)
	local terminal = vim.env.HC_TERMINAL_ID
	if not terminal or terminal == "" then
		return on_found("not in an hc terminal")
	end
	hc({ "get", terminal, "--json" }, function(got)
		local info = json_of(got, "hc get")
		local tab = info and (info.labels or {})["herdr.tab"]
		if not tab then
			return on_found("no tab for this terminal")
		end
		hc({ "ls", "--json", "--label", "herdr.tab=" .. tab }, function(listed)
			local data, why = json_of(listed, "hc ls")
			if not data then
				return on_found(why)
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

local function last_at(text, needle)
	return text:match(".*()" .. vim.pesc(needle))
end

local function paste_bytes(text, replay)
	local on, off = last_at(replay, "\27[?2004h"), last_at(replay, "\27[?2004l")
	if on and (not off or on > off) then
		return "\27[200~" .. text:gsub("\27%[201~", "") .. "\27[201~"
	end
	return (text:gsub("\r\n", "\r"):gsub("\n", "\r"))
end

local function connect()
	local conn = { buf = "", frames = {}, exited = false }
	local hello
	local ok, proc = pcall(vim.system, { "hc", "connect" }, {
		stdin = true,
		stdout = function(_, data)
			if not data then
				return
			end
			conn.buf = conn.buf .. data
			if not hello then
				local nl = conn.buf:find("\n", 1, true)
				if not nl then
					return
				end
				hello, conn.buf = conn.buf:sub(1, nl - 1), conn.buf:sub(nl + 1)
			end
			local got_frames
			got_frames, conn.buf = read_frames(conn.buf)
			vim.list_extend(conn.frames, got_frames)
		end,
	}, function()
		conn.exited = true
	end)
	if not ok then
		return nil, "cannot run hc: " .. tostring(proc)
	end

	function conn.write(data)
		return pcall(function() proc:write(data) end)
	end
	function conn.wait_for(ms, cond)
		vim.wait(ms, function() return conn.exited or cond() end, 10)
		return cond()
	end
	function conn.close(okay, why)
		pcall(function() proc:write(nil) end)
		if not conn.exited then
			pcall(function() proc:kill(15) end)
		end
		return okay, why
	end

	conn.write(vim.json.encode({ jsonrpc = "2.0", id = 0, method = "hello", params = { framed = true } }) .. "\n")
	if not conn.wait_for(5000, function() return hello ~= nil end) then
		return nil, conn.close(false, "hc connect: no reply")
	end
	return conn
end

local function attach(conn, agent, info)
	conn.write(frame(0, DATA, vim.json.encode({ jsonrpc = "2.0", id = 1, method = "terminal.attach", params = {
		terminal = agent.address, cols = tonumber(info.cols) or 80, rows = tonumber(info.rows) or 24, history = 0 } })))
	local channel, attach_error
	conn.wait_for(5000, function()
		for _, f in ipairs(conn.frames) do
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
		return nil, "hc attach failed: " .. tostring(attach_error or "no reply")
	end
	return channel
end

-- 端末の今の画面（貼り付けモードが入っているかを読む）が届き終わるまで待ち、その中身を返す
local function replay_of(conn, channel)
	local deadline, seen = vim.uv.now() + 800, -1
	while vim.uv.now() < deadline and not conn.exited do
		vim.wait(150, function() return conn.exited end, 10)
		if #conn.frames == seen then
			break
		end
		seen = #conn.frames
	end
	local replay = {}
	for _, f in ipairs(conn.frames) do
		if f.channel == channel and f.kind == DATA then
			table.insert(replay, f.payload)
		end
	end
	return table.concat(replay)
end

local function paste(agent, text, submit)
	local info, why = json_of(vim.system({ "hc", "get", agent.address, "--json" }, { text = true }):wait(), "hc get")
	if not info then
		return false, why
	end
	local conn, connect_error = connect()
	if not conn then
		return false, connect_error
	end
	local channel, attach_error = attach(conn, agent, info)
	if not channel then
		return conn.close(false, attach_error)
	end
	conn.write(frame(channel, CREDIT, u32(1048576)))
	if not conn.write(frame(channel, DATA, paste_bytes(text, replay_of(conn, channel)))) then
		return conn.close(false, "hc connect: closed")
	end
	if submit then
		vim.wait(150, function() return conn.exited end, 10)
		conn.write(frame(channel, DATA, "\r"))
	end
	conn.write(frame(channel, CLOSE, ""))
	vim.wait(200, function() return conn.exited end, 10)
	return conn.close(true)
end

function T.deliver(opts)
	find_agent(function(err, agent)
		if err then
			return opts.on_error(err)
		elseif not agent then
			return
		end
		local ok, why = paste(agent, opts.build(agent), opts.submit)
		if ok then
			opts.on_sent(agent)
		else
			opts.on_error("paste failed: " .. first_line(why or "unknown"))
		end
	end)
end

return T
