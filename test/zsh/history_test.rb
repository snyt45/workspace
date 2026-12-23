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

  it "Ctrl+R は fzf の履歴検索を開き、Ctrl+T と Option+C は割り当てず、エラーを出さない" do
    sandbox.write("zdot/.zshrc", "PS1=\nsource #{File.join(Sandbox::DOTFILES, "zsh/.zshrc.d/history.zsh")}\n")
    typed = %w[^R ^T \\ec].map { "bindkey '#{it}'\n" }.join

    run = sandbox.run(["zsh", "-d", "-i"], env: { "ZDOTDIR" => sandbox.path("zdot") }, input: typed)

    search, *others = run.stdout.lines(chomp: true)
    assert_equal '"^R" fzf-history-widget', search, run.output
    assert_equal 2, others.size, run.output
    assert_empty others.grep(/fzf/)
    assert_equal [], run.stderr.lines.map(&:strip).reject(&:empty?) - ["(eval):1: can't change option: zle"]
  end
end
