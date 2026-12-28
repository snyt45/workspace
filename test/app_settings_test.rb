require "json"
require "minitest/autorun"
require_relative "../harness/test/sandbox"

describe "アプリの設定" do
  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

  it "git は .claude/.cc-writes/ の下のファイルだけを、未追跡のファイルとして出さない" do
    repository = sandbox.git_repository("repo")
    sandbox.write("repo/.claude/.cc-writes/note", "")
    sandbox.write("repo/.claude/rules.md", "")
    shown = sandbox.run(%w[git status --porcelain --untracked-files=all], chdir: repository,
                        env: { "XDG_CONFIG_HOME" => File.join(Sandbox::DOTFILES, "git/.config") })
    assert_equal ["?? .claude/rules.md"], shown.stdout.lines(chomp: true)
  end

  it "Spaceman は Heptabase の窓をワークスペース3に送る" do
    config = File.join(Sandbox::DOTFILES, "spaceman/Library/Application Support/Spaceman/config.toml")
    read = sandbox.run(["python3", "-c", "import json, sys, tomllib; print(json.dumps(tomllib.load(open(sys.argv[1], 'rb'))['rules']))", config])
    heptabase = read.json.select { it["bundle_id"] == "app.projectmeta.projectmeta" }
    assert_equal [["route", 3]], heptabase.map { it.values_at("action", "workspace") }
  end

  it "herdr-app は、拡大率・行の高さ・文字の幅・スクロールの速さ・文字の濃さの下限を 1.0 にし、合字と右から左の表示を使わない" do
    settings = JSON.parse(File.read(File.join(Sandbox::DOTFILES, "herdr-app/.config/herdr-app/settings.json")))
    expected = { "zoom" => 1.0, "terminal_line_height" => 1.0, "terminal_cell_width" => 1.0, "terminal_scroll_speed" => 1.0,
                 "minimum_contrast" => 1.0, "font_ligatures" => false, "terminal_rtl" => false }
    assert_equal expected, settings.slice(*expected.keys)
  end
end
