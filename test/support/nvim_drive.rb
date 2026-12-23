require_relative "../../harness/test/sandbox"

module NvimDrive
  ANSWER = { result: "これは答えです", session_id: "sess-1", is_error: false }.to_json

  def worktree_with_change(sandbox, repo)
    sandbox.git(repo, "add", ".")
    sandbox.git(repo, "commit", "-q", "-m", "first")
    tree = File.join(sandbox.root, "tree")
    sandbox.git(repo, "worktree", "add", "-q", tree, "-b", "side")
    File.write(File.join(tree, "app.rb"), "alpha\nchanged\ngamma\n")
    tree
  end

  def drive(sandbox, steps, claude_prints: ANSWER, claude_runs: "", timeout_ms: 120_000, repo_setup: nil)
    sandbox.fake_command("claude", then_ruby: <<~RUBY)
      File.write(File.join(BIN, "claude.input"), STDIN.read)
      #{claude_runs}
      print #{claude_prints.dump}
    RUBY
    repo = sandbox.git_repository("repo")
    File.write(File.join(repo, "app.rb"), "alpha\nbeta\ngamma\n")
    tree = repo_setup&.call(repo)
    script = sandbox.write("drive.lua", <<~LUA)
      vim.opt.rtp:append("#{File.join(Sandbox::DOTFILES, 'nvim/.config/nvim')}")
      vim.g.mapleader = ","
      local ask = require("features.ask")
      ask.timeout_ms = #{timeout_ms}
      ask.setup()
      require("features.agent").setup()
      local card = require("features.card")
      local messages = {}
      vim.notify = function(msg) messages[#messages + 1] = msg end
      local function keys(k) vim.api.nvim_feedkeys(vim.keycode(k), "x", false) end
      local function floats()
        return vim.tbl_filter(function(w) return vim.api.nvim_win_get_config(w).relative ~= "" end, vim.api.nvim_list_wins())
      end
      local function answer_text()
        local w = floats()[1]
        return w and table.concat(vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(w), 0, -1, false), "\\n") or ""
      end
      local function waited(text)
        vim.wait(5000, function() return answer_text():find(text, 1, true) ~= nil end, 20)
      end
      local function marks() return #vim.api.nvim_buf_get_extmarks(0, -1, 0, -1, {}) end
      vim.cmd("edit #{File.join(repo, 'app.rb')}")
      local out = {}
      #{steps}
      io.stdout:write(vim.json.encode(out))
    LUA
    result = sandbox.run(["nvim", "--headless", "--clean", "-l", script], chdir: repo, env: { "WORKTREE" => tree.to_s })
    flunk result.output unless result.success?
    JSON.parse(result.stdout)
  end

  FAKE_HC = <<~'RUBY'
    require "json"
    BIN = File.dirname(__FILE__)
    File.open(File.join(BIN, "hc.calls"), "a") { it.puts({ "argv" => ARGV }.to_json) }
    def frame(channel, kind, payload) = [channel, kind, payload.bytesize].pack("VCV") + payload
    case ARGV[0]
    when "get" then print({ labels: { "herdr.tab" => "tab1" }, cols: 80, rows: 24 }.to_json)
    when "ls" then print File.read(File.join(BIN, "agents.json"))
    when "connect"
      $stdin.binmode
      $stdout.binmode
      $stdin.gets
      print({ jsonrpc: "2.0", id: 0, result: {} }.to_json + "\n")
      $stdout.flush
      loop do
        header = $stdin.read(9)
        break unless header && header.bytesize == 9
        channel, kind, length = header.unpack("VCV")
        payload = $stdin.read(length)
        if channel == 0 && kind == 0
          File.open(File.join(BIN, "attached.txt"), "a") { it.puts JSON.parse(payload)["params"]["terminal"] }
          print frame(0, 0, { jsonrpc: "2.0", id: JSON.parse(payload)["id"], result: { channel: 5 } }.to_json)
          print frame(5, 0, "\e[?2004h")
          $stdout.flush
        elsif channel == 5 && kind == 0
          File.open(File.join(BIN, "pasted.txt"), "ab") { it.write(payload) }
        elsif kind == 2
          break
        end
      end
    end
  RUBY

  def fake_hc(sandbox, agents: %w[t5])
    cwd = sandbox.path("repo")
    terminals = agents.map { { address: it, agent: "claude-code", state: "live", cwd:, where: "x" } } + [{ address: "t8", agent: "zsh", state: "live", cwd: }]
    sandbox.write("bin/agents.json", { terminals: }.to_json)
    sandbox.write("bin/hc", "#!#{RbConfig.ruby}\n#{FAKE_HC}", executable: true)
  end

  def paste_done(sandbox, times: 1)
    file = sandbox.path("bin/attached.txt")
    %(vim.wait(8000, function() return vim.fn.filereadable("#{file}") == 1 and #vim.fn.readfile("#{file}") >= #{times} end, 20) vim.wait(500))
  end

  def pasted(sandbox)
    file = sandbox.path("bin/pasted.txt")
    File.exist?(file) ? File.binread(file).force_encoding("UTF-8") : nil
  end

  def attached(sandbox)
    file = sandbox.path("bin/attached.txt")
    File.exist?(file) ? File.readlines(file, chomp: true) : []
  end
end
