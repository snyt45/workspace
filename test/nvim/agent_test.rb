require "minitest/autorun"
require_relative "../support/nvim_sandbox"
require_relative "../support/nvim_drive"

describe "nvim の ,a ,A ,m ,M ,s ,S（Claude Code へ送る・コメントを溜める）" do
  include NvimDrive

  def hc_calls(sandbox) = sandbox.calls("hc")

  it ",a は参照と指示を貼って Enter まで押す（n は今の行、x は選んだ行）。hc send は使わない" do
    sandbox = NvimSandbox.new
    fake_hc(sandbox)
    out = drive(sandbox, <<~LUA)
      vim.env.HC_TERMINAL_ID = "t9"
      card.input = function(opts, done) out.prompt = opts.prompt done("ここを直して") end
      keys("j,a")
      #{paste_done(sandbox)}
      keys("ggVj,a")
      #{paste_done(sandbox, times: 2)}
    LUA
    assert_equal "❯ ", out["prompt"]
    assert_equal "\e[200~app.rb:2 ここを直して\e[201~\r\e[200~app.rb:1-2 ここを直して\e[201~\r", pasted(sandbox)
    assert_equal [], hc_calls(sandbox).select { it.first == "send" }
    sandbox.cleanup
  end

  it ",A で貼った下書きが入力欄に残っていても、,a は止まらず、続けて貼って送る。成功の後に失敗を出さない" do
    sandbox = NvimSandbox.new
    fake_hc(sandbox)
    out = drive(sandbox, <<~LUA)
      vim.env.HC_TERMINAL_ID = "t9"
      card.input = function(_, done) done("テスト") end
      keys("j,A")
      #{paste_done(sandbox)}
      keys(",A")
      #{paste_done(sandbox, times: 2)}
      keys(",a")
      #{paste_done(sandbox, times: 3)}
      out.messages = messages
    LUA
    assert_equal "\e[200~app.rb:2 \e[201~\e[200~app.rb:2 \e[201~\e[200~app.rb:2 テスト\e[201~\r", pasted(sandbox)
    assert_equal ["pasted to t5", "pasted to t5", "sent to t5"], out["messages"]
    sandbox.cleanup
  end

  it ",A は path:行 だけを入力欄に貼り、送らない" do
    sandbox = NvimSandbox.new
    fake_hc(sandbox)
    drive(sandbox, <<~LUA)
      vim.env.HC_TERMINAL_ID = "t9"
      keys("j,A")
      #{paste_done(sandbox)}
    LUA
    assert_equal "\e[200~app.rb:2 \e[201~", pasted(sandbox)
    assert_equal [], hc_calls(sandbox).select { it.first == "send" }
    sandbox.cleanup
  end

  it ",m は行の下に ❯ のカードを付け、同じ行でもう一度打つと編集になる" do
    sandbox = NvimSandbox.new
    out = drive(sandbox, <<~LUA)
      local answers = { "直して", "直して2" }
      local asked = {}
      card.input = function(opts, done) asked[#asked + 1] = opts.default or "" done(table.remove(answers, 1)) end
      keys("j,m")
      out.cards = #floats()
      out.body = answer_text()
      out.header = vim.wo[floats()[1]].winbar
      keys(",m")
      out.edited = answer_text()
      out.asked = asked
      keys(",M")
      out.after_list = messages
    LUA
    assert_equal [1, "直して"], out.values_at("cards", "body")
    assert_includes out["header"], "❯"
    assert_includes out["header"], "2"
    assert_equal ["", "直して"], out["asked"]
    assert_equal "直して2", out["edited"]
    sandbox.cleanup
  end

  it "コメントが1つも無い時の ,M は、一覧を開かずに知らせる" do
    sandbox = NvimSandbox.new
    out = drive(sandbox, <<~LUA)
      keys(",M")
      out.messages = messages
      out.floats = #floats()
    LUA
    assert_equal [["no comments"], 0], out.values_at("messages", "floats")
    sandbox.cleanup
  end

  it "コメントのある行で ,m を打つと、入力欄は1つだけ（今のコメント入り）で、カードは隠れ、直すとカードが更新される" do
    sandbox = NvimSandbox.new
    out = drive(sandbox, <<~LUA)
      keys(",m最初<CR>")
      local real_input = card.input
      card.input = function(opts, done)
        real_input(opts, done)
        out.visible = #vim.tbl_filter(function(w) return not vim.api.nvim_win_get_config(w).hide end, floats())
        out.edit_text = table.concat(vim.api.nvim_buf_get_lines(vim.api.nvim_get_current_buf(), 0, -1, false), "\\n")
      end
      keys(",m更新<CR>")
      out.cards = #floats()
      out.shown = #vim.tbl_filter(function(w) return not vim.api.nvim_win_get_config(w).hide end, floats())
      out.body = answer_text()
    LUA
    assert_equal [1, "最初"], out.values_at("visible", "edit_text"), "編集中に入力欄とカードが二重に出ている"
    assert_equal [1, 1, "最初更新"], out.values_at("cards", "shown", "body")
    sandbox.cleanup
  end

  it ",s は溜めたコメントをまとめて送り、送ったら消える。失敗した時は消えない" do
    sandbox = NvimSandbox.new
    fake_hc(sandbox)
    out = drive(sandbox, <<~LUA)
      vim.env.HC_TERMINAL_ID = "t9"
      local answers = { "一つ目", "二つ目" }
      card.input = function(_, done) done(table.remove(answers, 1)) end
      keys(",m")
      keys("jj,m")
      out.cards = #floats()
      keys(",s")
      #{paste_done(sandbox)}
      out.after = #floats()
      out.marks = marks()
    LUA
    assert_equal 2, out["cards"]
    assert_equal "\e[200~app.rb:1 一つ目\napp.rb:3 二つ目\e[201~\r", pasted(sandbox)
    assert_equal [0, 0], out.values_at("after", "marks")
    sandbox.cleanup

    sandbox = NvimSandbox.new
    fake_hc(sandbox, agents: [])
    out = drive(sandbox, <<~LUA)
      vim.env.HC_TERMINAL_ID = "t9"
      card.input = function(_, done) done("残る") end
      keys(",m")
      keys(",s")
      vim.wait(2000, function() return #messages > 0 end, 20)
      out.messages = messages
      out.cards = #floats()
    LUA
    assert_equal ["no agent in this tab"], out["messages"]
    assert_equal 1, out["cards"]
    sandbox.cleanup
  end

  it ",S はまとめて入力欄に貼るだけで、送らない" do
    sandbox = NvimSandbox.new
    fake_hc(sandbox)
    out = drive(sandbox, <<~LUA)
      vim.env.HC_TERMINAL_ID = "t9"
      card.input = function(_, done) done("貼る") end
      keys(",m")
      keys(",S")
      #{paste_done(sandbox)}
      out.after = #floats()
    LUA
    assert_equal "\e[200~app.rb:1 貼る\e[201~", pasted(sandbox)
    assert_equal [], hc_calls(sandbox).select { it.first == "send" }
    assert_equal 0, out["after"]
    sandbox.cleanup
  end

  it "コメントのカードは、コードにも別のカードにも重ならず、カードの中で ,m を打つと元の窓へ戻る" do
    sandbox = NvimSandbox.new
    out = drive(sandbox, <<~LUA)
      vim.o.lines = 40
      card.input = function(_, done) done("一行目\\n二行目") end
      keys(",m")
      keys("jj,m")
      vim.cmd("redraw")
      out.spans = vim.tbl_map(function(w)
        local top = vim.fn.win_screenpos(w)[1] - 1
        return { top, top + vim.api.nvim_win_get_height(w) + 1 }
      end, floats())
      out.code = {}
      for l = 1, 3 do out.code[l] = vim.fn.screenpos(0, l, 1).row end
      local origin = vim.api.nvim_get_current_win()
      vim.api.nvim_set_current_win(floats()[1])
      keys(",m")
      out.back = vim.api.nvim_get_current_win() == origin
      out.cards = #floats()
    LUA
    spans = out["spans"].sort
    assert_operator spans[0][1], :<, spans[1][0], "カードどうしが重なっている: #{spans}"
    out["code"].each { |row| spans.each { |top, bottom| refute row.between?(top, bottom), "カードがコードに重なっている: #{spans} #{out['code']}" } }
    assert_equal [true, 2], out.values_at("back", "cards")
    sandbox.cleanup
  end

  VISIBLE = "function() return #vim.tbl_filter(function(w) return not vim.api.nvim_win_get_config(w).hide end, floats()) end"

  it "カードは付けたファイルにだけ出て、同じ窓で別のファイルを開くと隠れ、戻ると付けた行の下に出る。隠れている間も送れる" do
    sandbox = NvimSandbox.new
    fake_hc(sandbox)
    out = drive(sandbox, <<~LUA)
      vim.env.HC_TERMINAL_ID = "t9"
      local visible = #{VISIBLE}
      keys("j,m直して<CR>")
      vim.wait(50)
      out.before = visible()
      vim.cmd("edit other.rb")
      vim.wait(50)
      out.on_other = visible()
      vim.cmd("buffer app.rb")
      vim.wait(50)
      vim.cmd("redraw")
      out.back = visible()
      out.line = vim.fn.screenpos(0, 2, 1).row
      out.top = vim.fn.win_screenpos(floats()[1])[1] - 1
      out.next_line = vim.fn.screenpos(0, 3, 1).row
      vim.cmd("buffer other.rb")
      vim.wait(50)
      keys(",s")
      #{paste_done(sandbox)}
    LUA
    assert_equal [1, 0, 1], out.values_at("before", "on_other", "back")
    assert out["top"].between?(out["line"] + 1, out["next_line"] - 1), "カードが付けた行の下に無い: #{out}"
    assert_equal "\e[200~app.rb:2 直して\e[201~\r", pasted(sandbox)
    sandbox.cleanup
  end

  it "同じファイルを別のタブで開くと、カードは見ているタブの付けた行の下に出る。元のタブに戻ると戻り、タブを閉じても消えない" do
    sandbox = NvimSandbox.new
    out = drive(sandbox, <<~LUA)
      local visible = #{VISIBLE}
      local function here()
        vim.wait(50)
        vim.cmd("redraw")
        local w = floats()[1]
        return {
          visible(), vim.api.nvim_win_get_tabpage(w) == vim.api.nvim_get_current_tabpage(),
          vim.api.nvim_win_get_config(w).win == vim.api.nvim_get_current_win(),
          vim.fn.win_screenpos(w)[1] - 1 > vim.fn.screenpos(0, 2, 1).row and vim.fn.win_screenpos(w)[1] - 1 < vim.fn.screenpos(0, 3, 1).row,
        }
      end
      keys("j,m直して<CR>")
      vim.cmd("tabnew app.rb")
      out.new_tab = here()
      vim.cmd("tabprevious")
      out.first_tab = here()
      vim.cmd("tabnext")
      vim.wait(50)
      vim.cmd("tabclose")
      out.after_close = here()
      out.body = answer_text()
    LUA
    assert_equal [1, true, true, true], out["new_tab"]
    assert_equal [1, true, true, true], out["first_tab"]
    assert_equal [1, true, true, true], out["after_close"]
    assert_equal "直して", out["body"]
    sandbox.cleanup
  end

  it "カードを付けた窓を閉じても、:only を打ってもコメントは残り、カードの窓を :q で閉じるか x を打つと消える" do
    sandbox = NvimSandbox.new
    out = drive(sandbox, <<~LUA)
      local visible = #{VISIBLE}
      vim.cmd("vsplit")
      keys(",m直して<CR>")
      vim.cmd("close")
      vim.wait(50)
      out.kept = visible()
      vim.cmd("only")
      vim.wait(50)
      out.only = visible()
      vim.api.nvim_set_current_win(floats()[1])
      vim.cmd("quit")
      vim.wait(50)
      out.quit = #card.cards
      keys(",m直して<CR>")
      vim.cmd("tabnew app.rb")
      vim.wait(50)
      vim.api.nvim_set_current_win(floats()[1])
      keys("x")
      vim.wait(50)
      out.x = { #card.cards, #floats(), marks() }
    LUA
    assert_equal [1, 1, 0, [0, 0, 0]], out.values_at("kept", "only", "quit", "x")
    sandbox.cleanup
  end

  it "カードを付けたファイルを :bd で閉じると隠れ、開き直すと付けた行に戻る。閉じている間も送れる" do
    sandbox = NvimSandbox.new
    fake_hc(sandbox)
    out = drive(sandbox, <<~LUA)
      vim.env.HC_TERMINAL_ID = "t9"
      local visible = #{VISIBLE}
      vim.cmd("edit other.rb | edit app.rb")
      keys("j,m直して<CR>")
      vim.cmd("bdelete")
      vim.wait(50)
      out.closed = visible()
      vim.cmd("edit app.rb")
      vim.wait(50)
      out.reopened = visible()
      out.header = vim.wo[floats()[1]].winbar
      out.marks = marks()
      vim.cmd("edit!")
      vim.wait(50)
      out.reloaded = marks()
      vim.cmd("bdelete")
      vim.wait(50)
      keys(",s")
      #{paste_done(sandbox)}
    LUA
    assert_equal [0, 1], out.values_at("closed", "reopened")
    assert_includes out["header"], "2"
    assert_equal [2, 2], out.values_at("marks", "reloaded"), "行の色か、カードの分の空きが戻っていない"
    assert_equal "\e[200~app.rb:2 直して\e[201~\r", pasted(sandbox)
    sandbox.cleanup
  end

  it ":bd の後に別のタブで開き直して上に行を足しても、送る参照は付けた行を指す" do
    sandbox = NvimSandbox.new
    fake_hc(sandbox)
    drive(sandbox, <<~LUA)
      vim.env.HC_TERMINAL_ID = "t9"
      vim.cmd("edit other.rb | edit app.rb")
      keys("j,m直して<CR>")
      vim.cmd("bdelete")
      vim.wait(50)
      vim.cmd("tabnew app.rb")
      vim.wait(50)
      vim.api.nvim_buf_set_lines(0, 0, 0, false, { "new" })
      keys(",s")
      #{paste_done(sandbox)}
    LUA
    assert_equal "\e[200~app.rb:3 直して\e[201~\r", pasted(sandbox)
    sandbox.cleanup
  end
end

describe "nvim の ,M（コメントの一覧から、付けた行へ飛ぶ）" do
  HELPERS = <<~LUA
    vim.api.nvim_exec_autocmds("User", { pattern = "VeryLazy" })
    vim.o.columns = 160
    vim.o.lines = 50
    local card = require("features.card")
    local out = {}
    local function keys(k) vim.api.nvim_feedkeys(vim.keycode(k), "x", false) end
    local function comment(file, line, text)
      vim.cmd("edit " .. file)
      vim.api.nvim_win_set_cursor(0, { line, 0 })
      card.input = function(_, done) done(text) end
      keys(",m")
    end
    local function picker() return Snacks.picker.get()[1] end
    local function open_list()
      keys(",M")
      vim.wait(5000, function()
        local p = picker()
        return p ~= nil and vim.api.nvim_get_current_win() == p.input.win.win and #p:items() == #card.cards and p:current() ~= nil
      end, 20)
    end
    local function choose(text)
      for i, item in ipairs(picker():items()) do
        if item.text:find(text, 1, true) then picker().list:view(i) end
      end
    end
    local function here()
      vim.wait(300)
      vim.cmd("redraw")
      local line = vim.fn.line(".")
      local below = false
      for _, c in ipairs(card.cards) do
        if c.buf == vim.api.nvim_get_current_buf() and card.rows_of(c) == line - 1 and not vim.api.nvim_win_get_config(c.win).hide then
          local top = vim.fn.win_screenpos(c.win)[1] - 1
          local row = vim.fn.screenpos(0, line, 1).row
          below = top > row and top <= row + 3
        end
      end
      return { vim.fs.basename(vim.api.nvim_buf_get_name(0)), line, below }
    end
    local function left()
      return { picker() ~= nil, vim.tbl_map(function(c) return c.text end, card.cards), picker() and #picker():items() or 0 }
    end
  LUA

  before do
    @sandbox = NvimSandbox.new
    @repo = @sandbox.git_repository("repo")
    %w[one.txt two.txt].each { |file| write(file, (1..30).map { |n| "#{file} line #{n}\n" }.join) }
    @sandbox.git(@repo, "add", ".")
    @sandbox.git(@repo, "commit", "-q", "-m", "first")
  end

  after { @sandbox.cleanup }

  def write(file, text) = File.write(File.join(@repo, file), text)

  def nvim(steps)
    script = @sandbox.write("list.lua", "#{HELPERS}\n#{steps}\nio.stdout:write(vim.json.encode(out))\n")
    @sandbox.read_with_checkout_config("dofile([[#{script}]])", chdir: @repo)
  end

  it "Enter は、選んだコメントのファイルの付けた行へ移り、カードは行の下に出る。:bd したファイルも開き直す" do
    out = nvim(<<~LUA)
      comment("one.txt", 12, "一つ目")
      comment("two.txt", 20, "二つ目")
      open_list()
      choose("一つ目")
      keys("<CR>")
      out.first = here()
      vim.cmd("bdelete")
      vim.cmd("edit two.txt")
      open_list()
      choose("一つ目")
      keys("<CR>")
      out.reopened = here()
      out.listed = vim.bo.buflisted
    LUA
    assert_equal ["one.txt", 12, true], out["first"]
    assert_equal ["one.txt", 12, true], out["reopened"]
    assert out["listed"], ":bd したバッファがバッファの一覧に戻っていない"
  end

  it "差分の画面で Enter を押すと、差分の画面のままファイルが切り替わり、付けた行へ移る" do
    %w[one.txt two.txt].each { write(it, File.read(File.join(@repo, it)).sub("line 3\n", "changed\n")) }
    out = nvim(<<~LUA)
      vim.cmd("DiffviewOpen")
      local lib = require("diffview.lib")
      local view = lib.get_current_view()
      local function shown(name)
        vim.wait(5000, function() return vim.fs.basename(vim.api.nvim_buf_get_name(0)) == name end, 20)
        vim.wait(500)
      end
      local function switch(name, line, text)
        view:set_file_by_path(name, true)
        shown(name)
        vim.api.nvim_win_set_cursor(0, { line, 0 })
        card.input = function(_, done) done(text) end
        keys(",m")
      end
      vim.wait(5000, function() return view.files:len() == 2 and view.cur_entry ~= nil end, 20)
      switch("one.txt", 12, "一つ目")
      switch("two.txt", 20, "二つ目")
      open_list()
      choose("一つ目")
      keys("<CR>")
      shown("one.txt")
      out.first = here()
      out.same_view = lib.get_current_view() == view
      out.entry = view.cur_entry.path
      out.tabs = #vim.api.nvim_list_tabpages()
      open_list()
      choose("二つ目")
      keys("<CR>")
      shown("two.txt")
      out.second = here()
    LUA
    assert_equal ["one.txt", 12, true], out["first"]
    assert_equal ["two.txt", 20, true], out["second"]
    assert_equal [true, "one.txt", 2], out.values_at("same_view", "entry", "tabs")
  end

  it "Ctrl+e は付けた行へ移り、今のコメントが入った入力欄を開く" do
    out = nvim(<<~LUA)
      comment("one.txt", 12, "一つ目")
      vim.cmd("edit two.txt")
      local real_input = require("features.card").input
      card.input = function(opts, done)
        out.at = { vim.fs.basename(vim.api.nvim_buf_get_name(0)), vim.fn.line(".") }
        out.default = opts.default
        done("直した")
      end
      open_list()
      keys("<C-e>")
      vim.wait(3000, function() return out.default ~= nil end, 20)
      out.after = here()
      out.body = card.cards[1].text
    LUA
    assert_equal [["one.txt", 12], "一つ目"], out.values_at("at", "default")
    assert_equal ["one.txt", 12, true], out["after"]
    assert_equal "直した", out["body"]
  end

  it "Ctrl+x は選んだコメントを消し、一覧は残りを出したまま。Tab で複数選ぶとまとめて消え、最後を消すと閉じる" do
    out = nvim(<<~LUA)
      comment("one.txt", 3, "一つ目")
      comment("one.txt", 12, "二つ目")
      comment("two.txt", 5, "三つ目")
      comment("two.txt", 20, "四つ目")
      open_list()
      choose("二つ目")
      keys("<C-x>")
      vim.wait(3000, function() return #picker():items() == 3 end, 20)
      out.one = left()
      choose("一つ目")
      keys("<Tab>")
      vim.wait(100)
      choose("三つ目")
      keys("<Tab>")
      vim.wait(100)
      keys("<C-x>")
      vim.wait(3000, function() return #picker():items() == 1 end, 20)
      out.many = left()
      keys("<C-x>")
      vim.wait(3000, function() return picker() == nil end, 20)
      out.last = left()
    LUA
    assert_equal [true, ["一つ目", "三つ目", "四つ目"], 3], out["one"]
    assert_equal [true, ["四つ目"], 1], out["many"]
    assert_equal [false, [], 0], out["last"]
  end

  it "一覧は、選んでいるコメントのコードを隣に見せ、使えるキーを枠に出す。プレビューにカードは乗らない" do
    out = nvim(<<~LUA)
      comment("one.txt", 12, "一つ目")
      vim.cmd("edit two.txt")
      open_list()
      local p = picker()
      vim.wait(3000, function()
        local buf = p.preview.win.buf
        return buf ~= nil and table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), " "):find("one.txt line 12", 1, true) ~= nil
      end, 20)
      vim.wait(200)
      out.line = vim.api.nvim_win_get_cursor(p.preview.win.win)[1]
      out.code = vim.api.nvim_buf_get_lines(p.preview.win.buf, 11, 12, false)[1]
      out.title = p.title
      out.card_hidden = vim.api.nvim_win_get_config(card.cards[1].win).hide
    LUA
    assert_equal [12, "one.txt line 12", true], out.values_at("line", "code", "card_hidden")
    %w[Enter Ctrl+e Ctrl+x Tab].each { assert_includes out["title"], it }
  end

  WAIT_FOR_DIFF = <<~LUA
    local lib = require("diffview.lib")
    local function diff(command)
      vim.cmd(command)
      local view = lib.get_current_view()
      vim.wait(5000, function() return view.cur_entry ~= nil and vim.api.nvim_buf_get_name(0) ~= "" end, 20)
      vim.wait(500)
      return view
    end
    local function jump_to(text)
      open_list()
      choose(text)
      keys("<CR>")
      vim.wait(1500)
    end
  LUA

  def commit_change(file, text)
    write(file, text)
    @sandbox.git(@repo, "commit", "-q", "-am", "change")
  end

  def numbered(name) = (1..30).map { |n| "#{name} line #{n}\n" }.join

  it "差分に付けたバッファが出ない時は、差分の画面を残し、新しいタブで付けたバッファを開く" do
    commit_change("one.txt", "added\n#{numbered("one.txt")}")
    out = nvim(<<~LUA)
      #{WAIT_FOR_DIFF}
      comment("one.txt", 13, "一つ目")
      vim.api.nvim_buf_set_lines(0, 0, 0, false, { "more" })
      vim.cmd("write")
      vim.cmd("edit two.txt")
      local view = diff("DiffviewOpen HEAD~1..HEAD")
      jump_to("一つ目")
      out.at = here()
      out.text = vim.api.nvim_get_current_line()
      out.view_alive = vim.api.nvim_tabpage_is_valid(view.tabpage) and lib.get_current_view() == nil
      out.window = { vim.wo.diff, vim.wo.winfixbuf }
    LUA
    assert_equal [["one.txt", 14, true], "one.txt line 12", true], out.values_at("at", "text", "view_alive")
    assert_equal [false, false], out["window"]
  end

  it "DiffviewFileHistory の画面では、差分の窓を変えず、別のタブで開く" do
    commit_change("one.txt", numbered("one.txt").sub("line 3\n", "changed\n"))
    out = nvim(<<~LUA)
      #{WAIT_FOR_DIFF}
      comment("two.txt", 20, "二つ目")
      vim.cmd("edit one.txt")
      local view = diff("DiffviewFileHistory one.txt")
      jump_to("二つ目")
      out.at = here()
      out.view_alive = vim.api.nvim_tabpage_is_valid(view.tabpage) and lib.get_current_view() == nil
      out.errors = vim.v.errmsg
    LUA
    assert_equal [["two.txt", 20, true], true, ""], out.values_at("at", "view_alive", "errors")
  end

  it "差分の版のバッファに付けたコメントは、どの窓にも出ていなくても、作業ツリーでなくそのバッファへ移る" do
    commit_change("one.txt", "added\n#{numbered("one.txt")}")
    commit_change("two.txt", "added\n#{numbered("two.txt")}")
    @sandbox.git(@repo, "reset", "-q", "--soft", "HEAD~2")
    @sandbox.git(@repo, "commit", "-q", "-m", "both")
    write("one.txt", "more\nmore\n#{numbered("one.txt")}")
    out = nvim(<<~LUA)
      #{WAIT_FOR_DIFF}
      local view = diff("DiffviewOpen HEAD~1..HEAD")
      view:set_file_by_path("one.txt", true)
      vim.wait(1500)
      local buf = vim.api.nvim_get_current_buf()
      vim.api.nvim_win_set_cursor(0, { 13, 0 })
      card.input = function(_, done) done("版の上") end
      keys(",m")
      view:set_file_by_path("two.txt", true)
      vim.wait(1500)
      vim.cmd("tabfirst")
      jump_to("版の上")
      out.same_buffer = vim.api.nvim_get_current_buf() == buf
      out.text = vim.api.nvim_get_current_line()
      local asked = false
      card.input = function() asked = true end
      vim.api.nvim_win_set_cursor(0, { 20, 0 })
      keys(",m")
      out.asked = asked
    LUA
    assert_equal [true, "one.txt line 12", false], out.values_at("same_buffer", "text", "asked"), "差分の画面の外の版のバッファは、参照するファイルが無い"
  end
end
