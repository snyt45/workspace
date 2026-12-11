require "minitest/autorun"
require_relative "../support/herdr_mods_sandbox"

describe "herdr_mods.rb" do
  let(:sandbox) { HerdrModsSandbox.new }
  before { @commit = sandbox.publish(HerdrModsSandbox::INSTALL_NEEDING_HERDR) }
  after { sandbox.cleanup }

  it "Herdr が動いていれば全部を入れ、入れたコミットを控える" do
    sandbox.herdr_is_up
    result = sandbox.run_herdr_mods
    assert_equal 0, result.exit_code, result.output
    assert sandbox.installed?("own") && sandbox.installed?("nvim")
    assert_equal @commit, sandbox.recorded_commit
    refute sandbox.herdr_was_opened?
  end

  it "Herdr が動いていなければ、裏で開いて待ってから入れる" do
    result = sandbox.run_herdr_mods(open_starts_herdr: true)
    assert_equal 0, result.exit_code, result.output
    assert sandbox.herdr_was_opened?
    assert sandbox.installed?("nvim")
    assert_equal @commit, sandbox.recorded_commit
  end

  it "控えと同じコミットは入れ直さない" do
    sandbox.herdr_is_up
    sandbox.run_herdr_mods
    result = sandbox.run_herdr_mods
    assert_includes result.stdout, "== sample-mod already installed"
    assert_equal 1, sandbox.install_runs
  end

  it "Herdr が答えないままなら、Herdr が要る物を飛ばし、控えずに 0 で終わる" do
    result = sandbox.run_herdr_mods
    assert_equal 0, result.exit_code, result.output
    assert sandbox.installed?("own")
    refute sandbox.installed?("nvim")
    assert_nil sandbox.recorded_commit
    assert_includes result.stdout, "== sample-mod skipped (it needs Herdr running)"
    assert_equal 1, result.stdout.scan("Open Herdr, then run mise run herdr-mods again").size
  end

  it "飛ばした物は、Herdr が動いてから打ち直すと入る" do
    sandbox.run_herdr_mods
    sandbox.herdr_is_up
    result = sandbox.run_herdr_mods
    assert_equal 0, result.exit_code, result.output
    assert sandbox.installed?("nvim")
    assert_equal @commit, sandbox.recorded_commit
  end

  it "Herdr が答えるのに入れ方が失敗したら、控えずに 1 で止まる" do
    sandbox.herdr_is_up
    sandbox.publish(HerdrModsSandbox::BROKEN_INSTALL)
    result = sandbox.run_herdr_mods
    assert_equal 1, result.exit_code
    assert_includes result.stderr, "herdr_mods.rb: sample-mod: install failed"
    assert_nil sandbox.recorded_commit
  end

  it "~/.config/herdr-app に入れたときは、入れ方が実ファイルに替えた keys.json を、最後に link.rb でリンクに戻す" do
    sandbox.install_into_the_default_app_home
    sandbox.keys_json_in_dotfiles
    sandbox.publish(HerdrModsSandbox::INSTALL_REPLACING_KEYS_LINK)
    result = sandbox.run_herdr_mods
    assert_equal 0, result.exit_code, result.output
    assert sandbox.keys_json_is_a_link?
  end

  it "--help で使い方を出す" do
    result = sandbox.run_herdr_mods("--help")
    assert_equal 0, result.exit_code
    assert_includes result.stdout, "usage: herdr_mods.rb"
  end

  it "リポジトリに無いコミットは 1 で止まる" do
    sandbox.herdr_is_up
    sandbox.list("0" * 40)
    assert_equal 1, sandbox.run_herdr_mods.exit_code
  end
end
