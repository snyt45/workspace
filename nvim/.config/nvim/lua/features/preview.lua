-- 今のファイル（Markdown・画像）を、herdr-app の file-preview で、この nvim の場所に出す。nvim は閉じず、端末を裏に回す（terminal.park）。
-- 出すのはペインの見出しの Preview、戻るのはプレビューの q か見出しの Source（herdr-mods の pane-header・preview-back）。
-- 理由: 裏に回った端末からはタブのラベル herdr.tab が消えるので、戻る時のために preview-back.pane と preview-back.tab を端末に付けていく。
local M = {}

local KINDS = {
	md = true, markdown = true, mdx = true,
	png = true, jpg = true, jpeg = true, gif = true, webp = true, bmp = true, ico = true, svg = true,
}
local LABEL = "preview-back"

local function run(argv)
	local r = vim.system(argv, { text = true }):wait()
	if r.code ~= 0 then
		return nil, vim.trim(r.stdout .. r.stderr)
	end
	local ok, data = pcall(vim.json.decode, r.stdout)
	return ok and type(data) == "table" and data or {}
end

local function app(command, args)
	return run({ "herdr-app", "do", command, vim.json.encode(args) })
end

local function previewable(file)
	return KINDS[vim.fn.fnamemodify(file, ":e"):lower()]
end

local function warn(msg)
	vim.notify(msg, vim.log.levels.WARN)
end

-- 理由: nvim の枠と逆の向き（row なら下、column なら右）に割ると入れ子になり、ほかのペインの幅は変わらない。同じ向きだと出し入れのたびに幅が隣へ流れる。
local function across(tab, pane)
	local request = vim.json.encode({ jsonrpc = "2.0", id = 1, method = "doc.get", params = { name = "herdr-app" } })
	local r = vim.system({ "hc", "connect" }, { stdin = request .. "\n", text = true, timeout = 5000 }):wait()
	local ok, reply = pcall(vim.json.decode, (r.stdout or ""):match("[^\n]+") or "")
	local doc = ok and type(reply) == "table" and type(reply.result) == "table" and reply.result.value
	if type(doc) ~= "table" then
		return nil
	end
	local function parent_of(node)
		for _, child in ipairs(node.children or {}) do
			if child.id == pane then
				return node
			end
			local found = parent_of(child)
			if found then
				return found
			end
		end
	end
	for _, space in ipairs(doc.spaces or {}) do
		for _, t in ipairs(space.tabs or {}) do
			if t.id == tab then
				local parent = parent_of(t.root)
				return parent and parent.type == "column" and "right" or "down"
			end
		end
	end
end

local function open_preview(file)
	local me = vim.env.HC_TERMINAL_ID
	local here
	for _, space in ipairs((run({ "herdr-app", "ls" }) or {}).spaces or {}) do
		for _, tab in ipairs(space.tabs or {}) do
			for _, t in ipairs(tab.terminals or {}) do
				if t.terminal == me and t.pane then
					here = { pane = t.pane, tab = tab.id }
				end
			end
		end
	end
	if not here then
		warn("この nvim のペインが herdr-app に見つかりません")
		return
	end
	local direction = across(here.tab, here.pane)
	if not direction then
		warn("herdr-app の配置が読めませんでした")
		return
	end
	local made, err = app("pane.split", {
		pane = here.pane, direction = direction, mod = "file-preview", props = { preview = file, tab = here.tab },
	})
	if not made or not made.pane then
		warn("プレビューを開けませんでした: " .. (err or ""))
		return
	end
	-- 理由: 目印が付かないと戻れなくなる
	if not run({ "hc", "label", me, LABEL .. ".pane=" .. made.pane, LABEL .. ".tab=" .. here.tab }) then
		app("pane.close", { pane = made.pane })
		warn("プレビューを開けませんでした（端末に目印を付けられない）")
		return
	end
	app("terminal.park", { terminal = me })
	-- 理由: 見ていないタブへフォーカスを移すと、画面がそのタブに変わる
	if (run({ "herdr-app", "status" }) or {}).tab == here.tab then
		app("pane.focus", { pane = made.pane })
	end
end

function M.setup()
	local me = vim.env.HC_TERMINAL_ID
	if not me or vim.fn.executable("hc") == 0 then
		return
	end
	local shown = ""
	local function tell(file)
		if file == shown then
			return
		end
		shown = file
		local on = file ~= ""
		return vim.system({
			"hc", "label", me,
			LABEL .. ".file=" .. file,
			LABEL .. ".server=" .. (on and vim.v.servername or ""),
			LABEL .. ".nvim=" .. (on and vim.v.progpath or ""),
		})
	end
	local group = vim.api.nvim_create_augroup("preview_button", { clear = true })
	vim.api.nvim_create_autocmd({ "VimEnter", "BufEnter", "BufFilePost" }, {
		group = group,
		callback = function()
			-- 理由: 画面の無い nvim（--headless）が、同じ端末の nvim のラベルを上書きしない
			if #vim.api.nvim_list_uis() == 0 then
				return
			end
			-- 理由: ツリーや検索の窓に移っても、直前のファイルのままにする
			if vim.bo.buftype ~= "" then
				return
			end
			local file = vim.fn.expand("%:p")
			tell(previewable(file) and file or "")
		end,
	})
	vim.api.nvim_create_autocmd("VimLeavePre", {
		group = group,
		callback = function()
			local job = tell("")
			if job then
				job:wait(1000)
			end
		end,
	})
end

function M.toggle()
	if not vim.env.HC_TERMINAL_ID or vim.fn.executable("herdr-app") == 0 then
		warn("プレビューは herdr-app の中の nvim でだけ使えます")
		return
	end
	local file = vim.fn.expand("%:p")
	if not previewable(file) then
		warn("プレビューできるのは Markdown と画像です")
		return
	end
	-- 理由: 描くのは保存された中身
	vim.cmd("silent update")
	if vim.fn.filereadable(file) == 0 then
		warn("まだ保存されていないファイルです")
		return
	end
	open_preview(file)
end

return M
