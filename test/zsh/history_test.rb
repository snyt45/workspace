require "minitest/autorun"
require_relative "../../harness/test/sandbox"

describe "zsh の履歴" do
  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

  it "同じコマンドを2回打つと、新しい1つだけを残す" do
    history = sandbox.path("zdot/history")
    sandbox.write("zdot/.zshrc", <<~ZSH)
      HISTFILE=#{history}
      HISTSIZE=100
      SAVEHIST=100
      source #{File.join(Sandbox::DOTFILES, "zsh/.zshrc.d/history.zsh")}
    ZSH

    run = sandbox.run(["zsh", "-d", "-i"], env: { "ZDOTDIR" => sandbox.path("zdot") }, input: "true first\ntrue second\ntrue first\n")

    assert run.success?, run.output
    assert_equal ["true second", "true first"], File.readlines(history, chomp: true)
  end
end
