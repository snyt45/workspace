require "minitest/autorun"
require_relative "../support/portless_proxy_sandbox"

describe "portless-proxy/install.sh" do
  let(:sandbox) { PortlessProxySandbox.new }
  after { sandbox.cleanup }

  it "plist を ~/Library/LaunchAgents に写し、launchctl bootstrap で入れる" do
    result = sandbox.install
    assert_equal 0, result.exit_code, result.output
    assert_equal File.read(PortlessProxySandbox::PLIST_IN_DOTFILES), sandbox.installed_plist
    assert_equal %w[print bootstrap], sandbox.launchctl_calls
  end

  it "入っていれば bootout し、消えたのを確かめてから bootstrap する" do
    sandbox.proxy_is_registered
    result = sandbox.install
    assert_equal 0, result.exit_code, result.output
    assert_equal %w[print bootout print bootstrap], sandbox.launchctl_calls
  end

  it "launchctl が失敗したら、そこで止まる" do
    result = sandbox.install(bootstrap_fails: true)
    refute result.success?
  end
end
