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

  it ",m は行の下に ❯ のカードを付け、同じ行でもう一度打つと編集になる。,M で消せる" do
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
      vim.ui.select = function(items, _, done)
        out.listed = #items
        done(items[1])
      end
      local step = 0
      local select = vim.ui.select
      vim.ui.select = function(items, opts, done)
        step = step + 1
        if step == 1 then return select(items, opts, done) end
        done("delete")
      end
      keys(",M")
      out.after_delete = #floats()
    LUA
    assert_equal [1, "直して"], out.values_at("cards", "body")
    assert_includes out["header"], "❯"
    assert_includes out["header"], "2"
    assert_equal ["", "直して"], out["asked"]
    assert_equal "直して2", out["edited"]
    assert_equal [1, 0], out.values_at("listed", "after_delete")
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
end
