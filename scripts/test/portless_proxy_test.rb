require "minitest/autorun"
require_relative "support/launchctl_world"

describe "portless-proxy/install.sh" do
  before { @world = LaunchctlWorld.new }
  after { @world.cleanup }

  it "plist を ~/Library/LaunchAgents に写し、launchctl bootstrap で入れる" do
    result = @world.run
    assert_equal 0, result.exit_code, result.output
    assert_equal File.read(LaunchctlWorld::PLIST_IN_DOTFILES), @world.installed_plist
    assert_equal %w[print bootstrap], @world.launchctl_calls
  end

  it "入っていれば bootout し、消えたのを確かめてから bootstrap する" do
    @world.proxy_is_registered
    result = @world.run
    assert_equal 0, result.exit_code, result.output
    assert_equal %w[print bootout print bootstrap], @world.launchctl_calls
  end

  it "launchctl が失敗したら、そこで止まる" do
    result = @world.run(bootstrap_fails: true)
    refute result.success?
  end
end
