require "minitest/autorun"
require_relative "../../support/pick_name_sandbox"

describe "pick_name" do
  let(:sandbox) { PickNameSandbox.new }
  after { sandbox.cleanup }

  it "その役の名前のうち、生きている端末の name ラベルに無い物を1つ返す" do
    result = sandbox.pick("worker", used: ["moss"])

    assert_equal [0, "fern\n"], [result.exit_code, result.stdout]
  end

  it "役が違う名前は返さない" do
    assert_equal "ace\n", sandbox.pick("lead").stdout
  end

  it "空きが無いときは、何も出さず 1 で終わる" do
    result = sandbox.pick("worker", used: %w[moss fern])

    assert_equal [1, "", ""], [result.exit_code, result.stdout, result.stderr]
  end

  it "--help で使い方を出し、知らない引数は道具の名前つきの文で 1 で終わる" do
    help = sandbox.run_ruby(PickNameSandbox::PICK_NAME, "--help")
    wrong = sandbox.run_ruby(PickNameSandbox::PICK_NAME, "boss")

    assert_equal [0, true], [help.exit_code, help.stdout.include?("usage: pick_name.rb lead|worker")]
    assert_equal [1, "pick_name: usage: pick_name.rb lead|worker\n"], [wrong.exit_code, wrong.stderr]
  end
end
