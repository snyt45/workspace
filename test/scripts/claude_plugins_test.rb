require "minitest/autorun"
require_relative "../../harness/test/sandbox"

describe "mise run claude-plugins" do
  settings_file = "claude/.claude/settings.json"
  task = File.read(File.join(Sandbox::DOTFILES, "mise.toml"))[/^\[tasks\.claude-plugins\]\n.*?^run = '''\n(.*?)^'''/m, 1]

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
  before { sandbox.write(settings_file, settings.to_json) }
  after { sandbox.cleanup }

  define_method(:run_task) { sandbox.run(["sh", "-o", "errexit", "-c", task]) }

  it "settings.json の配布元を全部足した後に、有効なプラグインだけを入れる" do
    sandbox.fake_command("claude")
    result = run_task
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
    refute_equal 0, run_task.exit_code
    assert_empty(sandbox.calls("claude").select { it[1] == "install" })
  end

  it "settings.json を読めなければ、何も足さず、入れずにエラーで終わる" do
    sandbox.fake_command("claude")
    ["{", settings.except("extraKnownMarketplaces").to_json, settings.except("enabledPlugins").to_json].each do |unreadable|
      sandbox.write(settings_file, unreadable)
      refute_equal 0, run_task.exit_code, unreadable
    end
    refute File.exist?(sandbox.path("bin/claude.calls"))
  end

  it "settings.json は、Heptabase の配布元とプラグインを宣言する" do
    declared = JSON.parse(File.read(File.join(Sandbox::DOTFILES, settings_file)))
    assert_equal "heptameta/heptabase-cli-skills", declared.dig("extraKnownMarketplaces", "heptabase-cli-skills", "source", "repo")
    assert_equal true, declared.dig("enabledPlugins", "heptabase@heptabase-cli-skills")
  end
end
