require "minitest/autorun"
require_relative "../../harness/test/sandbox"

describe "scripts/claude_plugins.rb" do
  script = "scripts/claude_plugins.rb"
  settings_file = "claude/.claude/settings.json"

  let(:sandbox) { Sandbox.new }
  let(:settings) do
    {
      "extraKnownMarketplaces" => {
        "notes" => { "source" => { "source" => "github", "repo" => "acme/notes-skills" } },
        "tools" => { "source" => { "source" => "github", "repo" => "acme/tools" } },
      },
      "enabledPlugins" => { "notes@notes" => true, "unused@tools" => false, "lint@tools" => true },
    }
  end
  before do
    sandbox.write(script, File.read(File.join(Sandbox::DOTFILES, script)), executable: true)
    sandbox.write(settings_file, settings.to_json)
  end
  after { sandbox.cleanup }

  define_method(:run_script) { sandbox.run([sandbox.path(script)]) }

  it "settings.json の配布元を全部足した後に、有効なプラグインだけを入れる" do
    sandbox.fake_command("claude")
    result = run_script
    assert_equal 0, result.exit_code, result.output
    assert_equal [
      %w[plugin marketplace add acme/notes-skills],
      %w[plugin marketplace add acme/tools],
      %w[plugin install notes@notes],
      %w[plugin install lint@tools],
    ], sandbox.calls("claude")
  end

  it "配布元を足せなければ、プラグインを入れずにエラーで終わる" do
    sandbox.fake_command("claude", exit_code: 1)
    refute_equal 0, run_script.exit_code
    assert_empty(sandbox.calls("claude").select { it[1] == "install" })
  end

  it "settings.json が壊れているか、空か、キーが足りなければ、claude を呼ばずにエラーで終わる" do
    sandbox.fake_command("claude")
    ["{", "", settings.except("extraKnownMarketplaces").to_json, settings.except("enabledPlugins").to_json].each do |incomplete|
      sandbox.write(settings_file, incomplete)
      refute_equal 0, run_script.exit_code, incomplete
    end
    refute File.exist?(sandbox.path("bin/claude.calls"))
  end

  it "settings.json は、Heptabase の配布元とプラグインを宣言する" do
    declared = JSON.parse(File.read(File.join(Sandbox::DOTFILES, settings_file)))
    assert_equal "heptameta/heptabase-cli-skills", declared.dig("extraKnownMarketplaces", "heptabase-cli-skills", "source", "repo")
    assert_equal true, declared.dig("enabledPlugins", "heptabase@heptabase-cli-skills")
  end

  it "mise.toml の claude-plugins は、このスクリプトを呼ぶだけにする" do
    task = File.read(File.join(Sandbox::DOTFILES, "mise.toml"))[/^\[tasks\.claude-plugins\]\n(.*?)^(?=\[)/m, 1]
    assert_equal "'./#{script}'", task[/^run = (.*)/, 1]
  end
end
