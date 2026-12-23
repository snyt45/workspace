require "minitest/autorun"
require_relative "../harness/test/sandbox"

describe "パッケージの公開から7日待つ設定" do
  seven_days_in_minutes = "10080"
  listed, status = Open3.capture2("mise", "ls", "--installed", "--json")
  raise "mise ls が失敗した" unless status.success?
  versions = JSON.parse(listed)
  installed = { "pnpm 11" => %w[pnpm 11.], "pnpm 10" => %w[pnpm 10.], "npm" => %w[node 24.] }.transform_values do |name, major|
    versions.fetch(name, []).reverse.find { it["version"].start_with?(major) }&.fetch("install_path")
  end

  let(:sandbox) { Sandbox.new }
  before do
    linked = sandbox.run_ruby(File.join(Sandbox::DOTFILES, "scripts/link.rb"), env: { "DOTFILES_DIR" => Sandbox::DOTFILES, "HOME" => sandbox.folder("home") })
    assert linked.success?, linked.output
  end
  after { sandbox.cleanup }

  define_method(:config) do |tool, name|
    folder = installed.fetch(tool)
    skip "#{tool} が入っていない" unless folder
    sandbox.run([tool.split.first, "config", "get", name], env: {
      "HOME" => sandbox.path("home"), "XDG_CONFIG_HOME" => nil, "PATH" => "#{folder}:#{folder}/bin:#{ENV['PATH']}",
    }).stdout.strip
  end

  it "pnpm 11 は7日待ち、typescript と @types/* だけを除く" do
    assert_equal seven_days_in_minutes, config("pnpm 11", "minimumReleaseAge")
    assert_equal ["typescript", "@types/*"], JSON.parse(config("pnpm 11", "minimumReleaseAgeExclude"))
  end

  it "pnpm 10 は7日待つ" do
    assert_equal seven_days_in_minutes, config("pnpm 10", "minimum-release-age")
  end

  it "npm は7日待つ" do
    assert_equal "7", config("npm", "min-release-age")
  end
end
