require "minitest/autorun"
require_relative "../support/nvim_sandbox"

describe "nvim の :ReviewStart" do
  PICK_FROM_THE_LIST = <<~LUA
    vim.api.nvim_exec_autocmds("User", { pattern = "VeryLazy" })
    vim.cmd("ReviewStart")
    local picker = Snacks.picker.get()[1]
    vim.wait(5000, function() return #picker:items() == 3 end, 20)
    local listed = vim.tbl_map(function(item) return item.branch end, picker:items())
    local title = picker.title
    for i, item in ipairs(picker:items()) do
      if item.branch == "parent" then picker.list:view(i) end
    end
    picker:action("confirm")
    vim.wait(5000, function() return vim.g.review_base ~= nil and #vim.api.nvim_list_tabpages() == 2 end, 20)
    local view = require("diffview.lib").get_current_view()
    vim.wait(5000, function() return view.files:len() > 0 end, 20)
    local files = {}
    for _, file in view.files:iter() do files[#files + 1] = file.path end
    io.stdout:write(vim.json.encode({ title = title, listed = listed, base = vim.g.review_base, files = files }))
  LUA

  before do
    @sandbox = NvimSandbox.new
    @repo = @sandbox.git_repository("repo")
    commit("base.txt", at: "2026-01-01T00:00:00Z")
    @sandbox.git(@repo, "update-ref", "refs/remotes/origin/main", "HEAD")
    @sandbox.git(@repo, "switch", "-q", "-c", "parent")
    commit("parent.txt", at: "2026-01-02T00:00:00Z")
    @sandbox.git(@repo, "switch", "-q", "-c", "child")
    commit("child.txt", at: "2026-01-03T00:00:00Z")
    @sandbox.git(@repo, "worktree", "add", "-q", File.join(@sandbox.root, "parent-tree"), "parent")
  end

  after { @sandbox.cleanup }

  def commit(file, at:)
    File.write(File.join(@repo, file), "#{file}\n")
    @sandbox.git(@repo, "add", file)
    @sandbox.git(@repo, "commit", "-q", "-m", file, env: { "GIT_COMMITTER_DATE" => at })
  end

  it "比べる相手の一覧を出し、別の worktree で開いているブランチを選んでも、切り替えずに差分を開く" do
    shown = @sandbox.read_with_checkout_config(PICK_FROM_THE_LIST, chdir: @repo)
    assert_equal "いまのブランチと比べる相手", shown["title"]
    assert_equal ["origin/main", "parent", "main"], shown["listed"]
    assert_equal ["parent", ["child.txt"]], shown.values_at("base", "files")
    assert_equal "child", @sandbox.git(@repo, "branch", "--show-current")
  end

  it "引数に比べる相手を付けると、一覧を出さずに差分を開く" do
    shown = @sandbox.read_with_checkout_config(<<~LUA, chdir: @repo)
      vim.api.nvim_exec_autocmds("User", { pattern = "VeryLazy" })
      vim.cmd("ReviewStart origin/main")
      io.stdout:write(vim.json.encode({ pickers = #Snacks.picker.get(), base = vim.g.review_base, tabs = #vim.api.nvim_list_tabpages() }))
    LUA
    assert_equal({ "pickers" => 0, "base" => "origin/main", "tabs" => 2 }, shown)
  end
end
