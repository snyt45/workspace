require "minitest/autorun"
require_relative "support/herdr_mods_world"

describe "herdr_mods.rb" do
  before do
    @world = HerdrModsWorld.new
    @commit = @world.publish(HerdrModsWorld::INSTALL_NEEDING_HERDR)
  end

  after { @world.cleanup }

  it "Herdr が動いていれば全部を入れ、入れたコミットを控える" do
    @world.herdr_is_up
    result = @world.run
    assert_equal 0, result.exit_code, result.output
    assert @world.installed?("own") && @world.installed?("nvim")
    assert_equal @commit, @world.recorded_commit
    refute @world.herdr_was_opened?
  end

  it "Herdr が動いていなければ、裏で開いて待ってから入れる" do
    result = @world.run(open_starts_herdr: true)
    assert_equal 0, result.exit_code, result.output
    assert @world.herdr_was_opened?
    assert @world.installed?("nvim")
    assert_equal @commit, @world.recorded_commit
  end

  it "控えと同じコミットは入れ直さない" do
    @world.herdr_is_up
    @world.run
    result = @world.run
    assert_includes result.stdout, "== sample-mod already installed"
    assert_equal 1, @world.install_runs
  end

  it "Herdr が答えないままなら、Herdr が要る物を飛ばし、控えずに 0 で終わる" do
    result = @world.run
    assert_equal 0, result.exit_code, result.output
    assert @world.installed?("own")
    refute @world.installed?("nvim")
    assert_nil @world.recorded_commit
    assert_includes result.stdout, "== sample-mod skipped (it needs Herdr running)"
    assert_equal 1, result.stdout.scan("Open Herdr, then run mise run herdr-mods again").size
  end

  it "飛ばした物は、Herdr が動いてから打ち直すと入る" do
    @world.run
    @world.herdr_is_up
    result = @world.run
    assert_equal 0, result.exit_code, result.output
    assert @world.installed?("nvim")
    assert_equal @commit, @world.recorded_commit
  end

  it "Herdr が答えるのに入れ方が失敗したら、控えずに 1 で止まる" do
    @world.herdr_is_up
    @world.publish(HerdrModsWorld::BROKEN_INSTALL)
    result = @world.run
    assert_equal 1, result.exit_code
    assert_includes result.stderr, "herdr_mods.rb: sample-mod: install failed"
    assert_nil @world.recorded_commit
  end

  it "~/.config/herdr-app に入れたときは、入れ方が実ファイルに替えた keys.json を、最後に link.rb でリンクに戻す" do
    @world.install_into_the_default_app_home
    @world.keys_json_in_dotfiles
    @world.publish(HerdrModsWorld::INSTALL_REPLACING_KEYS_LINK)
    result = @world.run
    assert_equal 0, result.exit_code, result.output
    assert @world.keys_json_is_a_link?
  end

  it "--help で使い方を出す" do
    result = @world.run("--help")
    assert_equal 0, result.exit_code
    assert_includes result.stdout, "usage: herdr_mods.rb"
  end

  it "リポジトリに無いコミットは 1 で止まる" do
    @world.herdr_is_up
    @world.list("0" * 40)
    assert_equal 1, @world.run.exit_code
  end
end
