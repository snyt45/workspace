-- 今のファイル（Markdown・画像）を、この nvim の場所にプレビューとして出す（ペインの見出しの Preview ボタン）。
-- 描くのは herdr-app の herdr-nvim のプレビュー（Markdown・mermaid・画像）。nvim のプラグインは使わない。
-- nvim は閉じずに裏で動かしたままにするので、戻るとカーソルも開いていたバッファもそのまま。
-- 保存すると、プレビューが自分で描き直す。
-- 出すのは、ペインの見出しの Preview（herdr-mods の pane-header）。
-- 戻るのは、プレビューで q か、見出しの Source（keys.json の "mod:herdr-nvim" と、herdr-mods の preview-back）。
--
-- nvim が2種類あるので、入れ替え方も2つ:
-- - herdr-nvim の nvim（Cmd-Enter）: 見出しの Preview ボタンと同じ命令（herdr-nvim.swap:<タブ>:<ファイル>）を送る。入れ替えは herdr-nvim がする
-- - ふつうのペインの nvim: nvim の枠の中にプレビューを出し、この端末を裏に回す（terminal.park）。プレビューが nvim のいた場所に入る。
--   戻る時にどの端末かが分かるよう、端末にラベル preview-back.pane=<プレビューのペイン> と preview-back.tab=<タブ> を付けていく
--   （裏に回った端末からは、タブのラベル herdr.tab が消えるため）
-- どちらも、ほかのペインの幅は変えない（出す向きは across の説明、戻し方は preview-back の back.js）
local M = {}

-- herdr-nvim のプレビューが描ける物（herdr-nvim の preview.js の KINDS と同じ）
local KINDS = {
	md = true, markdown = true, mdx = true,
	png = true, jpg = true, jpeg = true, gif = true, webp = true, bmp = true, ico = true, svg = true,
}
-- 戻る時に preview-back が読む、端末のラベル（herdr-mods の mods/preview-back と同じ名前）
local LABEL = "preview-back"

-- コマンドを打って、出力を JSON として返す。失敗は nil
local function run(argv)
	local r = vim.system(argv, { text = true }):wait()
	if r.code ~= 0 then
		return nil, vim.trim(r.stdout .. r.stderr)
	end
	local ok, data = pcall(vim.json.decode, r.stdout)
	return ok and data or {}
end

local function app(command, args)
	return run({ "herdr-app", "do", command, vim.json.encode(args) })
end

local function warn(msg)
	vim.notify(msg, vim.log.levels.WARN)
end

-- herdr-nvim の nvim: herdr-nvim に入れ替えてもらう
local function swap_herdr_nvim(file)
	-- HERDR_TAB_ID は "<space>:<tab>"。命令にはタブだけを書く（herdr-nvim の raw_tab と同じ）
	local tab = vim.env.HERDR_TAB_ID:match("^[^:]*:(.*)$") or vim.env.HERDR_TAB_ID
	-- ファイルは decodeURIComponent で戻されるので、% や日本語の名前も崩れないように符号にする
	local encoded = file:gsub("[^%w%-_%.~/]", function(c)
		return string.format("%%%02X", c:byte())
	end)
	local _, err = run({ "herdr-app", "do", "herdr-nvim.swap:" .. tab .. ":" .. encoded, "{}" })
	if err then
		warn("プレビューに替えられませんでした: " .. err)
	end
end

-- プレビューを出す向き: この nvim のペインが入っている枠と逆の向き（横に並ぶ枠 row なら下、縦に並ぶ枠 column なら右）。
-- 逆に割ると、プレビューは nvim の枠の中に入れ子になり、nvim を裏に回すと、その枠をそのまま引き継ぐ（ほかのペインの幅は変わらない）。
-- 同じ向きに割ると、枠の並びに足されて、出し入れのたびに幅が隣へ流れていく。
-- 枠の形は herdr-app の配置（hc connect の doc.get）から読む。読めなければ nil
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

-- ふつうのペインの nvim: プレビューを nvim の枠の中に出して、この端末を裏に回す
local function swap_plain(file)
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
		pane = here.pane, direction = direction, mod = "herdr-nvim", props = { preview = file, tab = here.tab },
	})
	if not made or not made.pane then
		warn("プレビューを開けませんでした: " .. (err or ""))
		return
	end
	-- 目印が付かなければ、戻れなくなるので裏に回さない
	if not run({ "hc", "label", me, LABEL .. ".pane=" .. made.pane, LABEL .. ".tab=" .. here.tab }) then
		app("pane.close", { pane = made.pane })
		warn("プレビューを開けませんでした（端末に目印を付けられない）")
		return
	end
	app("terminal.park", { terminal = me })
	-- キーはプレビューへ（q で戻れるように）。ただし、このタブを見ている時だけ（見ていないタブへ移すと、画面がそのタブに変わる）
	if (run({ "herdr-app", "status" }) or {}).tab == here.tab then
		app("pane.focus", { pane = made.pane })
	end
end

-- ふつうのペインの nvim は、開いているファイルを端末のラベルに書く。見出し（herdr-mods の pane-header）が、
-- Markdown か画像の時に Preview ボタンを出し、押されたらこのラベルの nvim に toggle を頼む
function M.setup()
	local me = vim.env.HC_TERMINAL_ID
	if not me or vim.env.HERDR_NVIM_HOST == "app" or vim.fn.executable("hc") == 0 then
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
			-- 画面の無い nvim（--headless）は、同じ端末の nvim のラベルを上書きしない
			if #vim.api.nvim_list_uis() == 0 then
				return
			end
			-- ツリーや検索の窓に移っても、直前のファイルのままにする
			if vim.bo.buftype ~= "" then
				return
			end
			local file = vim.fn.expand("%:p")
			tell(KINDS[vim.fn.fnamemodify(file, ":e"):lower()] and file or "")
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
	local in_herdr_nvim = vim.env.HERDR_NVIM_HOST == "app" and vim.env.HERDR_TAB_ID
	if not in_herdr_nvim and (not vim.env.HC_TERMINAL_ID or vim.fn.executable("herdr-app") == 0) then
		warn("プレビューは herdr-app の中の nvim でだけ使えます")
		return
	end
	local file = vim.fn.expand("%:p")
	if file == "" or not KINDS[vim.fn.fnamemodify(file, ":e"):lower()] then
		warn("プレビューできるのは Markdown と画像です")
		return
	end
	-- 描くのは保存された中身なので、書きかけは先に保存する
	vim.cmd("silent update")
	if vim.fn.filereadable(file) == 0 then
		warn("まだ保存されていないファイルです")
		return
	end
	if in_herdr_nvim then
		swap_herdr_nvim(file)
	else
		swap_plain(file)
	end
end

return M
