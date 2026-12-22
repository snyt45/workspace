require "minitest/autorun"
require_relative "../support/nvim_sandbox"
require_relative "../support/nvim_drive"

describe "nvim の ,k と ,K（別の Claude に聞く）" do
  include NvimDrive

  def hc_calls(sandbox) = sandbox.calls("hc")

  DIFFVIEW = File.expand_path("~/.local/share/nvim/lazy/diffview-plus.nvim")
  RESUMED = { result: "続きの答えです", session_id: "sess-1", is_error: false }.to_json

  it "答えが窓に出て、カーソルは動かず、x で窓と印が消える。渡した物にパスと行が入る" do
    sandbox = NvimSandbox.new
    out = drive(sandbox, <<~LUA)
      keys("j,k")
      out.pending_marks = marks()
      out.pending_card = #floats()
      out.pending_text = answer_text()
      waited("これは答えです")
      out.answer = answer_text()
      out.in_origin = vim.api.nvim_get_current_win() ~= floats()[1]
      out.marks_with_answer = marks()
      keys(",k")
      out.entered = vim.api.nvim_get_current_win() == floats()[1]
      keys("x")
      out.floats_after = #floats()
      out.marks_after = marks()
    LUA
    assert_equal [2, 1, ""], out.values_at("pending_marks", "pending_card", "pending_text"), "聞いた時にすぐ、本文の空のカードが開くはず"
    assert_includes out["answer"], "これは答えです"
    assert out["in_origin"], "答えが届いてもカーソルを奪っている"
    assert out["entered"], "答えのある行でもう一度 ,k を打っても窓に入れない"
    assert_equal [0, 0], [out["floats_after"], out["marks_after"]]
    prompt = sandbox.input("claude")
    assert_includes prompt, "app.rb（行 2）"
    assert_includes prompt, "beta"
    assert_equal [File.realpath(File.join(sandbox.root, "repo"))], sandbox.call_folders("claude")
    assert_includes sandbox.calls("claude").first, "--safe-mode"
    sandbox.cleanup
  end

  it "選んだ行は、保存していない変更を含むバッファの中身で渡す。,K は質問を渡す" do
    sandbox = NvimSandbox.new
    out = drive(sandbox, <<~LUA)
      vim.api.nvim_buf_set_lines(0, 0, 3, false, { "one", "two", "three" })
      card.input = function(_, done) done("なぜ two ですか") end
      keys("Vj,K")
      waited("これは答えです")
      out.header = vim.wo[floats()[1]].winbar
    LUA
    assert_includes out["header"], "1-2"
    assert_includes out["header"], "なぜ two ですか"
    prompt = sandbox.input("claude")
    assert_includes prompt, "app.rb（行 1-2）"
    assert_includes prompt, "one\ntwo"
    assert_includes prompt, "なぜ two ですか"
    refute_includes prompt, "gamma"
    sandbox.cleanup
  end

  it "質問が空なら claude を呼ばない" do
    sandbox = NvimSandbox.new
    drive(sandbox, <<~LUA)
      card.input = function(_, done) done(nil) end
      keys(",K")
      vim.wait(300)
    LUA
    assert_equal [], sandbox.calls("claude")
    sandbox.cleanup
  end

  describe "入力欄（小さな浮き窓）" do
    def spy_icon
      <<~LUA
        local real_input = card.input
        card.input = function(opts, done)
          real_input(opts, done)
          out.icon = vim.wo[vim.api.nvim_get_current_win()].statuscolumn
        end
      LUA
    end

    it "Enter で送り、Shift+Enter と Ctrl+J は改行にする。聞く欄は ✦ " do
      sandbox = NvimSandbox.new
      out = drive(sandbox, <<~LUA)
        #{spy_icon}
        keys(",K一行目<S-CR>二行目<C-j>三行目<CR>")
        waited("これは答えです")
      LUA
      assert_includes out["icon"], "✦"
      assert_includes sandbox.input("claude"), "質問: 一行目\n二行目\n三行目"
      sandbox.cleanup
    end

    it "Esc で取り消すと、何も聞かず、入力欄も残らない" do
      sandbox = NvimSandbox.new
      out = drive(sandbox, <<~LUA)
        keys(",K途中<Esc>")
        out.floats = #floats()
        out.mode = vim.fn.mode()
        out.marks = marks()
        keys(",K<CR>")
        out.floats_empty = #floats()
      LUA
      assert_equal [0, "n", 0, 0], out.values_at("floats", "mode", "marks", "floats_empty")
      assert_equal [], sandbox.calls("claude")
      sandbox.cleanup
    end

    it "a の欄は ❯ で、複数行の指示は改行を含んだまま1回で貼って送る" do
      sandbox = NvimSandbox.new
      fake_hc(sandbox)
      out = drive(sandbox, <<~LUA)
        vim.env.HC_TERMINAL_ID = "t9"
        #{spy_icon}
        keys(",k")
        waited("これは答えです")
        keys(",k")
        keys("a上<S-CR>下<CR>")
        #{paste_done(sandbox)}
      LUA
      assert_includes out["icon"], "❯"
      assert_equal "\e[200~app.rb:1 上\n下\e[201~\r", pasted(sandbox)
      sandbox.cleanup
    end
  end

  it "worktree で開いた本物の diffview の古い版の行でも、worktree のトップで、リポジトリの中のパスと版つきで聞ける" do
    skip "diffview がこの機械に入っていない" unless File.directory?(DIFFVIEW)
    sandbox = NvimSandbox.new
    out = drive(sandbox, <<~LUA, repo_setup: ->(repo) { worktree_with_change(sandbox, repo) })
      vim.opt.rtp:append("#{DIFFVIEW}")
      vim.cmd("runtime! plugin/diffview.lua plugin/diffview.vim")
      require("diffview").setup({})
      local tree = vim.env.WORKTREE
      vim.cmd("cd " .. tree)
      vim.cmd("edit " .. tree .. "/app.rb")
      vim.cmd("DiffviewOpen")
      local function old_side()
        for _, w in ipairs(vim.api.nvim_list_wins()) do
          local name = vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(w))
          if name:match("^diffview://") and not name:match("null$") and not name:match("/panels/") then return w end
        end
      end
      local view = require("diffview.lib").get_current_view()
      vim.wait(10000, function() return #view.files.working > 0 end, 50)
      vim.wait(2000, function() return view.cur_entry ~= nil end, 50)
      if not view.cur_entry then view:next_file() end
      vim.wait(10000, function() return old_side() ~= nil end, 50)
      out.bufs = vim.tbl_map(vim.api.nvim_buf_get_name, vim.api.nvim_list_bufs())
      if not old_side() then io.stdout:write(vim.json.encode(out)) return end
      vim.api.nvim_set_current_win(old_side())
      out.name = vim.api.nvim_buf_get_name(0)
      keys(",k")
      waited("これは答えです")
      out.answered = #floats()
    LUA
    assert_equal 1, out["answered"], out.to_s
    tree = File.realpath(File.join(sandbox.root, "tree"))
    assert_equal [tree], sandbox.call_folders("claude").map { File.realpath(it) }
    prompt = sandbox.input("claude")
    assert_includes prompt, "ファイル: app.rb（行"
    assert_includes prompt, "版 "
    refute_includes prompt, "worktrees"
    sandbox.cleanup
  end

  it "聞いた行の下のコードは、カードに隠れず押し下がり、x で元に戻る" do
    sandbox = NvimSandbox.new
    out = drive(sandbox, <<~LUA)
      vim.cmd("redraw")
      local gamma = function() vim.cmd("redraw") return vim.fn.screenpos(0, 3, 1).row end
      out.before = gamma()
      keys("j,k")
      waited("これは答えです")
      local card = floats()[1]
      out.card_bottom = vim.fn.win_screenpos(card)[1] + vim.api.nvim_win_get_height(card)
      out.during = gamma()
      keys(",k")
      keys("x")
      out.after = gamma()
      out.marks = marks()
    LUA
    assert_operator out["during"], :>, out["card_bottom"], "下の行がカードに隠れている"
    assert_equal out["before"], out["after"], "消しても元の位置に戻らない"
    assert_equal 0, out["marks"]
    sandbox.cleanup
  end

  it "カードの中で ,k ,K を打つと聞かずに元の窓へ戻り、どの順で押しても x で全部消える" do
    sandbox = NvimSandbox.new
    out = drive(sandbox, <<~LUA)
      local origin = vim.api.nvim_get_current_win()
      local asked = 0
      card.input = function(_, done) asked = asked + 1 done("q") end
      keys("j,k")
      waited("これは答えです")
      keys(",k")
      out.entered = vim.api.nvim_get_current_win() == floats()[1]
      keys(",k")
      out.back = vim.api.nvim_get_current_win() == origin
      keys(",K")
      out.entered_again = vim.api.nvim_get_current_win() == floats()[1]
      keys(",K")
      out.back_again = vim.api.nvim_get_current_win() == origin
      keys(",K")
      keys("V,k")
      out.visual_in_card = { vim.fn.mode(), vim.api.nvim_get_current_win() == origin }
      keys(",k")
      keys("V,K")
      keys("<Esc>")
      out.floats_mid = #floats()
      out.marks_mid = marks()
      out.asked = asked
      keys(",k")
      keys("x")
      out.floats_after = #floats()
      out.marks_after = marks()
    LUA
    assert out["entered"] && out["back"] && out["entered_again"] && out["back_again"], out.to_s
    assert_equal ["n", true], out["visual_in_card"], "カードの中の選択から元の窓へ戻れていない"
    assert_equal [1, 2, 0], out.values_at("floats_mid", "marks_mid", "asked"), "カードの中から新しい問い合わせが始まっている"
    assert_equal [0, 0], out.values_at("floats_after", "marks_after"), "消せない枠が残っている"
    assert_equal 1, sandbox.calls("claude").size
    sandbox.cleanup
  end

  [[",k", nil], [",K", "なぜですか"]].each do |key, question|
    it "#{key} のカードで i を押すと、同じ session_id で --resume して続きを頼み、前の答えの下に積む" do
      sandbox = NvimSandbox.new
      resumed = "if ARGV.include?('--resume') then print #{RESUMED.dump}; exit; end"
      out = drive(sandbox, <<~LUA, claude_runs: resumed)
        local prompts = {}
        card.input = function(opts, done)
          prompts[#prompts + 1] = opts.prompt
          done(({ #{question ? "\"#{question}\", " : ""}"日本語にして" })[#prompts])
        end
        keys("j#{key}")
        waited("これは答えです")
        out.first = answer_text()
        keys(",k")
        keys("i")
        out.waiting = answer_text()
        waited("続きの答えです")
        out.answer = answer_text()
        out.header = vim.wo[floats()[1]].winbar
        out.cards = #floats()
        out.prompts = prompts
      LUA
      assert_equal "これは答えです", out["first"], "最初の答えは指示なしで始まるはず"
      assert_equal "これは答えです\n\n✦ 日本語にして", out["waiting"], "待つ間も前の答えと送った指示が見える"
      assert_equal "これは答えです\n\n✦ 日本語にして\n続きの答えです", out["answer"]
      assert_includes out["header"], question if question
      refute_includes out["header"], "日本語にして"
      assert_equal 1, out["cards"]
      assert_equal "✦ ", out["prompts"].last
      first, second = sandbox.calls("claude")
      refute_includes first, "--resume"
      assert_equal %w[--resume sess-1], second.each_cons(2).find { |a, _| a == "--resume" }
      assert_includes second, "--safe-mode"
      assert_equal "日本語にして", sandbox.input("claude")
      sandbox.cleanup
    end
  end

  describe "a（同じタブの Claude Code へ送る）" do
    def agent_steps
      <<~LUA
        vim.env.HC_TERMINAL_ID = "t9"
        card.input = function(opts, done) out.prompt = opts.prompt done("ここを直して") end
        keys("j,k")
        waited("これは答えです")
        keys(",k")
        keys("a")
      LUA
    end

    it "同じタブの claude-code が1つなら、参照と指示を貼って Enter を押す。カードの答えは送らない" do
      sandbox = NvimSandbox.new
      fake_hc(sandbox)
      out = drive(sandbox, <<~LUA)
        #{agent_steps}
        #{paste_done(sandbox)}
        out.card = answer_text()
      LUA
      assert_equal [["get", "t9", "--json"], ["ls", "--json", "--label", "herdr.tab=tab1"]], hc_calls(sandbox).first(2)
      assert_equal "\e[200~app.rb:2 ここを直して\e[201~\r", pasted(sandbox)
      assert_equal "❯ ", out["prompt"]
      assert_equal "これは答えです", out["card"]
      sandbox.cleanup
    end

    it "claude-code が2つなら選ばせ、選んだほうへ送る" do
      sandbox = NvimSandbox.new
      fake_hc(sandbox, agents: %w[t5 t6])
      drive(sandbox, <<~LUA)
        vim.ui.select = function(items, _, done) done(items[2]) end
        #{agent_steps}
        #{paste_done(sandbox)}
      LUA
      assert_equal ["t6"], attached(sandbox)
      sandbox.cleanup
    end

    it "同じタブに claude-code がいなければ、カードの中に赤で1行出る（会話は残る）" do
      sandbox = NvimSandbox.new
      fake_hc(sandbox, agents: [])
      out = drive(sandbox, <<~LUA)
        #{agent_steps}
        waited("no agent in this tab")
        out.card = answer_text()
      LUA
      assert_equal "これは答えです\n\nno agent in this tab", out["card"]
      assert_equal 2, hc_calls(sandbox).size
      sandbox.cleanup
    end

    it "hc の端末の中でなければ、hc を呼ばずにカードの中に出す" do
      sandbox = NvimSandbox.new
      fake_hc(sandbox)
      out = drive(sandbox, <<~LUA)
        card.input = function(_, done) done("x") end
        keys(",k")
        waited("これは答えです")
        vim.env.HC_TERMINAL_ID = nil
        keys(",k")
        keys("a")
        out.card = answer_text()
      LUA
      assert_equal "これは答えです\n\nnot in an hc terminal", out["card"]
      assert_equal [], hc_calls(sandbox)
      sandbox.cleanup
    end
  end

  it "続きの失敗は、カードの中に赤で1行出る。その後 x で消える" do
    sandbox = NvimSandbox.new
    failed = "if ARGV.include?('--resume') then print #{{ result: "boom\nmore", is_error: true }.to_json.dump}; exit; end"
    out = drive(sandbox, <<~LUA, claude_runs: failed)
      card.input = function(_, done) done("続けて") end
      keys(",k")
      waited("これは答えです")
      keys(",k")
      keys("i")
      waited("claude failed")
      out.card = answer_text()
      keys("x")
      out.floats = #floats()
    LUA
    assert_equal "これは答えです\n\n✦ 続けて\n\nclaude failed: boom", out["card"]
    assert_equal 0, out["floats"]
    sandbox.cleanup
  end

  it "i で会話が伸びても、カードはコードにも別のカードにも重ならない。上限を超えたらカードの中でスクロールする" do
    sandbox = NvimSandbox.new
    long = { result: (1..9).map { |n| "- 項目#{n}: Neovim では ask.lua の EXPLAIN を使って、行の説明を頼む。答えは日本語の Markdown で、短く返ります。" }.join("\n"),
             session_id: "sess-1", is_error: false }.to_json
    out = drive(sandbox, <<~LUA, claude_prints: long)
      vim.o.columns = 100
      vim.o.lines = 50
      local text = {}
      for i = 1, 24 do text[i] = "line " .. i end
      vim.api.nvim_buf_set_lines(0, 0, -1, false, text)
      local code_window = vim.api.nvim_get_current_win()
      card.input = function(_, done) done("続けて") end
      local function card_text(w) return table.concat(vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(w), 0, -1, false), "\\n") end
      local function answers_in(w) return select(2, card_text(w):gsub("項目9", "")) end
      local function wait_answers(w, n) vim.wait(5000, function() return answers_in(w) >= n end, 20) end
      vim.api.nvim_win_set_cursor(0, { 12, 0 })
      keys(",k")
      local first = floats()[1]
      wait_answers(first, 1)
      vim.api.nvim_win_set_cursor(0, { 16, 0 })
      keys(",k")
      wait_answers(floats()[2], 1)
      vim.api.nvim_win_set_cursor(0, { 12, 0 })
      local function back_to_code()
        vim.wait(5000, function() return vim.api.nvim_get_current_win() == code_window end, 20)
      end
      for n = 2, 3 do
        back_to_code()
        vim.api.nvim_win_set_cursor(0, { 12, 0 })
        keys(",k")
        keys("i")
        wait_answers(first, n)
        keys(",k")
      end
      vim.wait(100)
      back_to_code()
      vim.cmd("redraw")
      local spans = {}
      for _, w in ipairs(floats()) do
        local top = vim.fn.win_screenpos(w)[1] - 1
        spans[#spans + 1] = { top, top + vim.api.nvim_win_get_height(w) + 1 }
      end
      out.spans = spans
      out.code_rows = {}
      out.window_moved = vim.api.nvim_get_current_win() ~= code_window
      out.current_buffer_lines = vim.api.nvim_buf_line_count(0)
      for l = 1, out.window_moved and 0 or 24 do
        local row = vim.fn.screenpos(0, l, 1).row
        if row > 0 then out.code_rows[#out.code_rows + 1] = row end
      end
      out.heights = vim.tbl_map(vim.api.nvim_win_get_height, floats())
    LUA
    refute out["window_moved"], "窓がずれた: 測る前の今の窓が、コードの窓ではなくカードの窓（行数 #{out["current_buffer_lines"]}）"
    spans = out["spans"].sort
    assert_equal 2, spans.size
    spans.each_cons(2) { |a, b| assert_operator a[1], :<, b[0], "カードどうしが重なっている: #{spans} code=#{out["code_rows"]} h=#{out["heights"]}" }
    spans.each do |top, bottom|
      hidden = out["code_rows"].select { it.between?(top, bottom) }
      assert_equal [], hidden, "カードがコードの行に重なっている: #{spans} #{out['code_rows']}"
    end
    sandbox.cleanup
  end

  it "失敗は理由を1行、カードの中に出す。x で消える" do
    sandbox = NvimSandbox.new
    failure = { result: "Credit balance is too low\nmore", is_error: true }.to_json
    out = drive(sandbox, <<~LUA, claude_prints: failure)
      keys(",k")
      waited("claude failed")
      out.card = answer_text()
      keys(",k")
      keys("x")
      out.floats = #floats()
      out.marks = marks()
    LUA
    assert_equal "claude failed: Credit balance is too low", out["card"]
    assert_equal [0, 0], [out["marks"], out["floats"]]
    sandbox.cleanup
  end

  it "時間切れは理由をカードの中に出す" do
    sandbox = NvimSandbox.new
    out = drive(sandbox, <<~LUA, claude_runs: "sleep 5", timeout_ms: 300)
      keys(",k")
      waited("timed out")
      out.card = answer_text()
    LUA
    assert_equal "timed out after 1s", out["card"]
    sandbox.cleanup
  end

  it "claude が無ければ、カードの中にそう出す" do
    sandbox = NvimSandbox.new
    out = drive(sandbox, <<~LUA)
      vim.env.PATH = "/usr/bin:/bin"
      keys(",k")
      out.card = answer_text()
    LUA
    assert_equal "claude not found", out["card"]
    sandbox.cleanup
  end
end
