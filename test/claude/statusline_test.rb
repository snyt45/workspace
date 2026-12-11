require "minitest/autorun"
require_relative "../support/statusline_sandbox"

describe "statusline" do
  let(:sandbox) { StatuslineSandbox.new }
  after { sandbox.cleanup }

  it "JSON からモデルと各欄を「名前 棒 N%」で並べ、渡されない欄は出さない" do
    expected = " Opus 5.5 \e[2m│\e[0m ctx \e[38;2;63;200;80m█▎░░░░░░░░ 12%\e[0m " \
               "\e[2m│\e[0m 5h \e[38;2;255;150;60m██████▎░░░ 62%\e[0m "

    assert_equal expected, sandbox.line(ctx: 12.5, five_hour: 62.5)
  end

  it "モデルの名前が無ければ Claude と出す" do
    result = sandbox.run_ruby(StatuslineSandbox::STATUSLINE, input: "{}")

    assert_equal " Claude ", result.stdout
  end

  it "usage は画面のステータス行から 5h と 7d を読む" do
    result = sandbox.usage(sandbox.screen_line(ctx: 20, five_hour: 47, seven_day: 56))

    assert_equal "5h 47% 7d 56%\n", result.stdout
  end

  it "usage は 0% の欄も読み、無い欄は 0% と読む" do
    assert_equal "5h 0% 7d 0%\n", sandbox.usage(sandbox.screen_line(five_hour: 0, seven_day: 0)).stdout
    assert_equal "5h 0% 7d 31%\n", sandbox.usage(sandbox.screen_line(ctx: 22, seven_day: 31)).stdout
  end

  it "usage は画面のいちばん下のステータス行を使う" do
    older = sandbox.screen_line(five_hour: 10, seven_day: 10)
    newer = sandbox.screen_line(five_hour: 12, seven_day: 30)

    assert_equal "5h 12% 7d 30%\n", sandbox.usage(older, "output", newer).stdout
  end

  it "usage は 5h も 7d も無い画面と、hc の失敗を、道具の名前つきの文で 1 で終わる" do
    no_line = sandbox.usage(sandbox.screen_line(ctx: 20), "output")
    hc_failed = sandbox.usage_when_hc_fails

    assert_equal [1, "statusline: no status line with a 5h or 7d field on the screen\n"], [no_line.exit_code, no_line.stderr]
    assert_equal 1, hc_failed.exit_code
    assert_match(/\Astatusline: hc read T1 failed/, hc_failed.stderr)
  end

  it "--help で使い方を出し、知らない引数は道具の名前つきの文で 1 で終わる" do
    help = sandbox.run_ruby(StatuslineSandbox::STATUSLINE, "--help")
    wrong = sandbox.run_ruby(StatuslineSandbox::STATUSLINE, "nope")

    assert_equal [0, true], [help.exit_code, help.stdout.include?("usage: statusline.rb")]
    assert_equal [1, "statusline: usage: statusline.rb [usage [<terminal>]]\n"], [wrong.exit_code, wrong.stderr]
  end
end
