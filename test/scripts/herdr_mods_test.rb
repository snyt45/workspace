require "minitest/autorun"
require_relative "../support/herdr_mods_sandbox"

describe "herdr_mods.rb" do
  let(:sandbox) { HerdrModsSandbox.new }
  before { @commit = sandbox.publish(HerdrModsSandbox::INSTALL) }
  after { sandbox.cleanup }

  it "入れ方を走らせ、入れたコミットを控える" do
    result = sandbox.run_herdr_mods
    assert_equal 0, result.exit_code, result.output
    assert sandbox.installed?
    assert_equal @commit, sandbox.recorded_commit
  end

  it "控えと同じコミットは入れ直さない" do
    sandbox.run_herdr_mods
    result = sandbox.run_herdr_mods
    assert_includes result.stdout, "== sample-mod already installed"
    assert_equal 1, sandbox.install_runs
  end

  it "入れ方が失敗したら、控えずに 1 で止まる" do
    sandbox.publish(HerdrModsSandbox::BROKEN_INSTALL)
    result = sandbox.run_herdr_mods
    assert_equal 1, result.exit_code
    assert_includes result.stderr, "herdr_mods.rb: sample-mod: install failed"
    assert_nil sandbox.recorded_commit
  end

  it "--help で使い方を出す" do
    result = sandbox.run_herdr_mods("--help")
    assert_equal 0, result.exit_code
    assert_includes result.stdout, "usage: herdr_mods.rb"
  end

  it "リポジトリに無いコミットは 1 で止まる" do
    sandbox.list("0" * 40)
    assert_equal 1, sandbox.run_herdr_mods.exit_code
  end
end
