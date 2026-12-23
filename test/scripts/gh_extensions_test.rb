require "minitest/autorun"
require_relative "../../harness/test/sandbox"

describe "gh_extensions.rb" do
  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

  let(:list) { sandbox.write("gh-extensions.txt", "# 見出し\n\ngithub/gh-pr-artifact  v0.3.0\n") }

  def run_gh_extensions(installed: "")
    sandbox.fake_command("gh", replies: { "extension list" => installed })
    sandbox.run_ruby(File.join(Sandbox::DOTFILES, "scripts/gh_extensions.rb"), env: { "GH_EXTENSIONS_LIST" => list })
  end

  it "入っていなければ、版を固定して入れる" do
    result = run_gh_extensions

    assert_equal 0, result.exit_code, result.output
    assert_equal [["extension", "list"], ["extension", "install", "github/gh-pr-artifact", "--pin", "v0.3.0"]], sandbox.calls("gh")
  end

  it "同じ版が入っていれば、何もしない" do
    result = run_gh_extensions(installed: "gh pr-artifact\tgithub/gh-pr-artifact\tv0.3.0\n")

    assert_includes result.stdout, "== github/gh-pr-artifact v0.3.0 already installed"
    assert_equal [["extension", "list"]], sandbox.calls("gh")
  end

  it "別の版が入っていれば、消して固定した版を入れ直す" do
    run_gh_extensions(installed: "gh pr-artifact\tgithub/gh-pr-artifact\tv0.5.1\n")

    assert_equal [["extension", "list"], ["extension", "remove", "pr-artifact"], ["extension", "install", "github/gh-pr-artifact", "--pin", "v0.3.0"]], sandbox.calls("gh")
  end

  it "gh が失敗したら 1 で終わる" do
    sandbox.fake_command("gh", exit_code: 1)
    result = sandbox.run_ruby(File.join(Sandbox::DOTFILES, "scripts/gh_extensions.rb"), env: { "GH_EXTENSIONS_LIST" => list })

    assert_equal 1, result.exit_code
  end
end
