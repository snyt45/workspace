require "minitest/autorun"
require_relative "../../harness/test/sandbox"

describe "scripts/system.sh" do
  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

  it "画面の4隅のどれにも、何もしない設定を書き込む" do
    %w[defaults softwareupdate gh].each { sandbox.fake_command(it) }
    sandbox.write("scripts/portless-proxy/install.sh", "#!/bin/sh\n", executable: true)
    sandbox.write("zdot/.zshenv", "function /usr/bin/pgrep { return 0 }\n")

    run = sandbox.run([File.join(Sandbox::DOTFILES, "scripts/system.sh")], env: { "ZDOTDIR" => sandbox.path("zdot") })

    assert run.success?, run.output
    %w[tl tr bl br].each do |corner|
      assert_includes sandbox.calls("defaults"), ["write", "com.apple.dock", "wvous-#{corner}-corner", "-int", "1"]
      assert_includes sandbox.calls("defaults"), ["write", "com.apple.dock", "wvous-#{corner}-modifier", "-int", "0"]
    end
  end
end
