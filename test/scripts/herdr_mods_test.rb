require "minitest/autorun"
require_relative "../../harness/test/sandbox"

describe "mise run herdr-mods" do
  task = File.read(File.join(Sandbox::DOTFILES, "mise.toml"))[/^\[tasks\.herdr-mods\]\n.*?^run = '''\n(.*?)^'''/m, 1]
  install = "#!/bin/sh\ncp \"$(dirname \"$0\")/mod.js\" \"$HOME/installed.js\"\n"
  github = "git@github.com:snyt45/herdr-mods.git"

  let(:sandbox) { Sandbox.new }
  let(:mods) { sandbox.path("home/work/herdr-mods") }
  let(:installed) { sandbox.path("home/installed.js") }
  before { sandbox.folder("home") }
  after { sandbox.cleanup }

  define_method(:put_repository) do |place, script: install|
    sandbox.git_repository(place)
    sandbox.write("#{place}/install.sh", script, executable: true)
    sandbox.write("#{place}/mod.js", "committed")
    sandbox.git(sandbox.path(place), "add", ".")
    sandbox.git(sandbox.path(place), "commit", "-q", "-m", "x")
  end

  define_method(:run_task_with_local_github) do
    sandbox.run(["sh", "-o", "errexit", "-c", task], env: {
      "HOME" => sandbox.path("home"), "GIT_CONFIG_COUNT" => "1",
      "GIT_CONFIG_KEY_0" => "url.#{sandbox.path('github')}.insteadOf", "GIT_CONFIG_VALUE_0" => github,
    })
  end

  it "~/work/herdr-mods が無ければ、GitHub の main の先頭を取ってきて入れる" do
    put_repository("github")
    result = run_task_with_local_github
    assert_equal 0, result.exit_code, result.output
    assert_equal "committed", File.read(installed)
    assert_equal sandbox.git(sandbox.path("github"), "rev-parse", "main"), sandbox.git(mods, "rev-parse", "HEAD")
  end

  it "~/work/herdr-mods があれば、未コミットの変更ごと今の中身を入れ、git の状態を変えない" do
    put_repository("home/work/herdr-mods")
    sandbox.git(mods, "switch", "-q", "-c", "work")
    sandbox.write("home/work/herdr-mods/mod.js", "editing")
    before = sandbox.git(mods, "status", "--porcelain", "--branch")
    result = run_task_with_local_github
    assert_equal 0, result.exit_code, result.output
    assert_equal "editing", File.read(installed)
    assert_equal before, sandbox.git(mods, "status", "--porcelain", "--branch")
  end

  it "取ってくるのに失敗したら、失敗で終わる" do
    refute run_task_with_local_github.success?
  end

  it "install.sh が失敗したら、失敗で終わる" do
    put_repository("home/work/herdr-mods", script: "#!/bin/sh\nexit 1\n")
    refute run_task_with_local_github.success?
  end
end
