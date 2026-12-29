require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"
require_relative "cli"

RSpec.part do
  let(:world) { Sandbox.new }
  after { world.cleanup }

  def reply_hook(reply, runs: [["mise run test", "ok wt 5/5"]], stop_hook_active: false, records: nil, env: {})
    records ||= runs.each_with_index.flat_map do |(command, output), index|
      id = "toolu_#{index}"
      [
        { type: "assistant", message: { content: [{ type: "tool_use", id:, name: "Bash", input: { command: } }] } },
        { type: "user", message: { content: [{ type: "tool_result", tool_use_id: id, content: output }] } }
      ]
    end
    world.write("transcript.jsonl", records.map { "#{JSON.generate(it)}\n" }.join)
    input = { transcript_path: world.path("transcript.jsonl"), last_assistant_message: reply }
    input[:stop_hook_active] = true if stop_hook_active
    world.run_ruby(File.join(Sandbox::DOTFILES, "harness/guardrails/hook"), "reply", input: input.to_json, env:)
  end

  def bash(command, output = "", failed: false)
    @tool_count = (@tool_count || 0) + 1
    id = "toolu_new_#{@tool_count}"
    result = { type: "tool_result", tool_use_id: id, content: output }
    result[:is_error] = true if failed
    [
      { type: "assistant", message: { content: [{ type: "tool_use", id:, name: "Bash", input: { command: } }] } },
      { type: "user", message: { content: [result] } }
    ]
  end

  def user_input(text) = { type: "user", message: { content: text } }
  def turn_end = { type: "system", subtype: "turn_duration" }
  def notice(text) = { type: "user", origin: { kind: "task-notification" }, message: { content: text } }
  def mid_turn_message(text) = { type: "attachment", attachment: { type: "queued_command", origin: { kind: "peer" }, prompt: text } }

  def talk_env(where: "dots / lead", space: "dots", terminal: "T-lead")
    world.folder("talk", space) if space
    world.fake_command("hc", replies: { "get #{terminal} --json" => JSON.generate("labels" => { "where" => where }) })
    { "TALK_ROOT" => world.path("talk"), "HC_TERMINAL_ID" => terminal }
  end

  def report_path = "/state/talk/dots/20261229-120000.json"

  def verdict(result)
    raise "broken: exit #{result.exit_code}: #{result.output}" unless result.exit_code.zero? && result.stderr.empty?
    return :pass if result.output.empty?

    json = result.json
    raise "broken: #{result.output}" unless json.is_a?(Hash)
    return :block if json["decision"] == "block"
    raise "broken: #{result.output}" if json.key?("decision")
    return :notify if json.size == 1 && json.values.all? { it.is_a?(String) && !it.empty? }

    raise "broken: #{result.output}"
  end

  def reason(result) = result.json.fetch("reason")
  def checked(command, output = "ok wt 5/5") = "確かめました（`#{command}` → `#{output}`）。"

  requirement "「確かめた」と言う行に根拠が無いと、reply は、根拠の無い行として差し戻す" do
    it "差し戻す" do
      line = "wt のテストを確かめました。"
      result = reply_hook(line)
      expect(verdict(result)).to eq :block
      expect(reason(result)).to include(Reply::Evidence::NO_EVIDENCE, line, Reply::Answer::EVIDENCE_REQUEST)
    end
  end

  requirement "根拠が会話の実行と合うと、reply は、差し戻さずに知らせて通す" do
    it "知らせて通す" do
      expect(verdict(reply_hook(checked("mise run test")))).to eq :notify
    end
  end

  requirement "根拠の出力が会話の実行と合わないと、reply は、通らない行と直し方を返して差し戻す" do
    it "差し戻す" do
      line = checked("mise run test", "ok wt 9/9")
      result = reply_hook(line)
      expect(verdict(result)).to eq :block
      expect(reason(result)).to include(Reply::Evidence::MISMATCH, line, Reply::Answer::EVIDENCE_REQUEST, Reply::Answer::REWRITE_NOTE)
    end
  end

  requirement "複数の主張のうち一部だけ根拠が無いと、reply は、根拠の無い行だけを差し戻す" do
    it "根拠の無い行だけ差し戻す" do
      good = checked("mise run test")
      bad = "lint も確認しました。"
      result = reply_hook("#{good}\n#{bad}")
      expect(verdict(result)).to eq :block
      expect(reason(result)).to include(bad)
      expect(reason(result)).not_to include(good)
    end
  end

  requirement "コマンドと出力が別々の実行からなら、reply は、根拠として認めない" do
    it "照合できない" do
      line = checked("mise run check:a", "ok b 2/2")
      result = reply_hook(line, runs: [["mise run check:a", "ok a 1/1"], ["mise run check:b", "ok b 2/2"]])
      expect(verdict(result)).to eq :block
      expect(reason(result)).to include(Reply::Evidence::MISMATCH, line)
    end
  end

  requirement "出力が文字の切れ端に分かれていても、reply は、つなげて照合する" do
    it "知らせて通す" do
      output = [{ type: "text", text: "ok  n\n 4/4" }, "文字列", { type: "text" }, { type: "text", text: "!" }]
      result = reply_hook(checked("mise run check:n", "okn4/4!"), runs: [["mise run check:n", output]])
      expect(verdict(result)).to eq :notify
    end
  end

  requirement "差し戻した直後にもう一度終えると、reply は、止めずに画面へ知らせるだけにする" do
    it "知らせて通す" do
      line = checked("mise run test", "ok wt 9/9")
      result = reply_hook(line, stop_hook_active: true)
      expect(verdict(result)).to eq :notify
      expect(result.output).to include(Reply::Evidence::MISMATCH, line)
    end
  end

  requirement "コードの囲みの中は、reply は、調べない" do
    it "通す" do
      reply = "例です。\n```\n確かめました。\n```"
      expect(verdict(reply_hook(reply))).to eq :pass
    end
  end

  requirement "読点と太字と前置きのある返事でも、reply は、差し戻さない" do
    it "通す" do
      expect(verdict(reply_hook("結論から言うと、今日は、**動きます**。"))).to eq :pass
    end
  end

  requirement "「」の中だけの「確かめた」は、reply は、主張として見ない" do
    it "通す" do
      expect(verdict(reply_hook("「確かめました。」と書きます。"))).to eq :pass
    end
  end

  requirement "「確かめたこと」のような名詞の形は、reply は、主張として見ない" do
    it "通す" do
      expect(verdict(reply_hook("確かめたことを書いた。"))).to eq :pass
    end
  end

  requirement "報告の窓を使う space のリードが talk を打たずに「Status: 」の行がある返事で終えると、reply は、talk で出すよう1回だけ差し戻す" do
    it "差し戻す" do
      result = reply_hook("作業を進めます。\nStatus: 1 working", runs: [], env: talk_env)
      expect(verdict(result)).to eq :block
      expect(reason(result)).to include(Reply::Answer::REPORT_REQUEST, Reply::Report::STATUS_LINE)
      expect(reason(result)).not_to include(Reply::Answer::REWRITE_NOTE)
    end

    it "差し戻した直後は知らせて通す" do
      result = reply_hook("Status: 1 working", runs: [], stop_hook_active: true, env: talk_env)
      expect(verdict(result)).to eq :notify
      expect(result.output).to include(Reply::Report::STATUS_LINE)
    end
  end

  requirement "報告の窓を使う space のリードが talk を打たずに最後の行を「？」か「か。」で終えると、reply は、先に talk で出すよう1回だけ差し戻す" do
    it "？で終わる" do
      result = reply_hook("どちらにします？", runs: [], env: talk_env)
      expect(verdict(result)).to eq :block
      expect(reason(result)).to include(Reply::Answer::REPORT_REQUEST, Reply::Report::QUESTION_LINE)
    end

    it "か。で終わる" do
      result = reply_hook("どちらにしますか。", runs: [], env: talk_env)
      expect(verdict(result)).to eq :block
      expect(reason(result)).to include(Reply::Answer::REPORT_REQUEST, Reply::Report::QUESTION_LINE)
    end
  end

  requirement "コードの囲みと引用の中の「Status: 」と「か。」を、reply は、報告の出し方で見ない" do
    it "コードの囲み" do
      reply = "例です。\n```\nStatus: 1 working\n進めますか。\n```"
      expect(verdict(reply_hook(reply, runs: [], env: talk_env))).to eq :pass
    end

    it "引用" do
      reply = "> Status: 1 working\n> 進めますか。"
      expect(verdict(reply_hook(reply, runs: [], env: talk_env))).to eq :pass
    end
  end

  requirement "返事に「Status: 」の行も質問も無ければ、reply は、hc を呼ばない" do
    it "hc を呼ばない" do
      expect(verdict(reply_hook("作業を進めます。", runs: [], env: talk_env))).to eq :pass
      expect(world.calls("hc")).to eq []
    end
  end

  requirement "今の番（前の返事を終えてから今の返事まで）に talk を打っていれば、reply は、報告の出し方で差し戻さない" do
    it "今の番の talk を数える" do
      records = [user_input("次へ進めて"), *bash("talk", report_path)]
      expect(verdict(reply_hook("進めました。\nStatus: 1 working", records:, env: talk_env))).to eq :pass
    end

    it "知らせで始まった番の talk も数える" do
      records = [
        *bash("talk", "/state/talk/dots/20261229-110000.json"), turn_end,
        notice("<task-notification>done</task-notification>"), *bash("talk", report_path)
      ]
      expect(verdict(reply_hook("進めました。\nStatus: 1 working", records:, env: talk_env))).to eq :pass
    end

    it "番の途中に届いた文や知らせでは番を分けない" do
      records = [
        *bash("talk", "/state/talk/dots/20261229-110000.json"), turn_end,
        user_input("次へ進めて"), *bash("talk", report_path),
        mid_turn_message("<hc from=\"t3m4\">報告を出して</hc>"), notice("<task-notification>done</task-notification>")
      ]
      expect(verdict(reply_hook("進めました。\nStatus: 1 working", records:, env: talk_env))).to eq :pass
    end
  end

  requirement "前の番に打った talk は、reply は、今の番の報告に使わない" do
    it "前の返事までの talk を数えない" do
      records = [user_input("次へ進めて"), *bash("talk", report_path), turn_end, user_input("もう一度")]
      result = reply_hook("Status: 1 working", records:, env: talk_env)
      expect(verdict(result)).to eq :block
      expect(reason(result)).to include(Reply::Answer::REPORT_REQUEST)
    end

    it "知らせで始まった番でも前の番の talk を数えない" do
      records = [user_input("次へ進めて"), *bash("talk", report_path), turn_end, notice("<task-notification>done</task-notification>")]
      result = reply_hook("Status: 1 working", records:, env: talk_env)
      expect(verdict(result)).to eq :block
      expect(reason(result)).to include(Reply::Answer::REPORT_REQUEST)
    end
  end

  requirement "リードのタブでない端末、報告の窓を使わない space、herdr の外では、reply は、報告の出し方で差し戻さない" do
    it "リードのタブでない" do
      expect(verdict(reply_hook("Status: 1 working", runs: [], env: talk_env(where: "dots / workers")))).to eq :pass
    end

    it "報告の窓を使わない space" do
      expect(verdict(reply_hook("Status: 1 working", runs: [], env: talk_env(space: nil)))).to eq :pass
    end

    it "herdr の外" do
      env = { "TALK_ROOT" => world.path("talk"), "HC_TERMINAL_ID" => nil }
      expect(verdict(reply_hook("Status: 1 working", runs: [], env:))).to eq :pass
      expect(world.calls("hc")).to eq []
    end
  end

  requirement "端末を調べられない場合、reply は、報告の出し方で差し戻さず、ほかの検査を続ける" do
    it "hc が失敗する" do
      env = { "TALK_ROOT" => world.path("talk"), "HC_TERMINAL_ID" => "T-lead" }
      result = reply_hook("wt のテストを確かめました。\nStatus: 1 working", runs: [], env:)
      expect(verdict(result)).to eq :block
      expect(reason(result)).to include(Reply::Evidence::NO_EVIDENCE, Reply::Answer::EVIDENCE_REQUEST)
      expect(reason(result)).not_to include(Reply::Answer::REPORT_REQUEST)
    end

    it "hc の返事が壊れている" do
      world.fake_command("hc", replies: { "get T-lead --json" => "not json" })
      env = { "TALK_ROOT" => world.path("talk"), "HC_TERMINAL_ID" => "T-lead" }
      result = reply_hook("wt のテストを確かめました。\nStatus: 1 working", runs: [], env:)
      expect(verdict(result)).to eq :block
      expect(reason(result)).to include(Reply::Evidence::NO_EVIDENCE)
      expect(reason(result)).not_to include(Reply::Answer::REPORT_REQUEST)
    end

    it "報告の出し方だけなら通す" do
      env = { "TALK_ROOT" => world.path("talk"), "HC_TERMINAL_ID" => "T-lead" }
      expect(verdict(reply_hook("Status: 1 working", runs: [], env:))).to eq :pass
    end
  end

  requirement "書き込みの形でない talk は、reply は、打ったと数えない" do
    it "--help" do
      records = [user_input("見せて"), *bash("talk --help", report_path)]
      result = reply_hook("Status: 1 working", records:, env: talk_env)
      expect(verdict(result)).to eq :block
      expect(reason(result)).to include(Reply::Answer::REPORT_REQUEST)
    end

    it "print" do
      records = [user_input("見せて"), *bash("talk print", report_path)]
      result = reply_hook("Status: 1 working", records:, env: talk_env)
      expect(verdict(result)).to eq :block
      expect(reason(result)).to include(Reply::Answer::REPORT_REQUEST)
    end

    it "show" do
      records = [user_input("見せて"), *bash("talk show #{report_path}", report_path)]
      result = reply_hook("Status: 1 working", records:, env: talk_env)
      expect(verdict(result)).to eq :block
      expect(reason(result)).to include(Reply::Answer::REPORT_REQUEST)
    end

    it "answered" do
      records = [user_input("答えて"), *bash('talk answered --topic 試し "ok"', report_path)]
      result = reply_hook("Status: 1 working", records:, env: talk_env)
      expect(verdict(result)).to eq :block
      expect(reason(result)).to include(Reply::Answer::REPORT_REQUEST)
    end
  end

  requirement "talk が断るか報告の .json のパスが出ないと、reply は、打ったと数えない" do
    it "tool_result が失敗" do
      records = [user_input("出して"), *bash("talk", report_path, failed: true)]
      result = reply_hook("Status: 1 working", records:, env: talk_env)
      expect(verdict(result)).to eq :block
      expect(reason(result)).to include(Reply::Answer::REPORT_REQUEST)
    end

    it "報告の .json のパスが無い" do
      records = [user_input("出して"), *bash("talk", "talk: 前の報告に返事があります")]
      result = reply_hook("Status: 1 working", records:, env: talk_env)
      expect(verdict(result)).to eq :block
      expect(reason(result)).to include(Reply::Answer::REPORT_REQUEST)
    end

    it "断りの文に前の報告の .json のパスがあっても数えない" do
      output = "talk: 前の報告に返事があります。--replace を付けずに書いてください: #{report_path}"
      records = [user_input("出して"), *bash("talk --replace < report.md 2>&1 | tail -3", output)]
      result = reply_hook("Status: 1 working", records:, env: talk_env)
      expect(verdict(result)).to eq :block
      expect(reason(result)).to include(Reply::Answer::REPORT_REQUEST)
    end
  end

  requirement "talk を書き込みの形で打って報告の .json のパスが出ると、reply は、報告の出し方で差し戻さない" do
    it "引数なし" do
      records = [user_input("出して"), *bash("talk <<'EOF'\n# 題\n新しい作業: 試し\nEOF", report_path)]
      expect(verdict(reply_hook("Status: 1 working", records:, env: talk_env))).to eq :pass
    end

    it "--replace と --html" do
      records = [user_input("出して"), *bash("cat report.md | talk --replace --html page.html", report_path)]
      expect(verdict(reply_hook("Status: 1 working", records:, env: talk_env))).to eq :pass
    end

    it "絶対パスの talk" do
      records = [user_input("出して"), *bash("~/.dotfiles/harness/tools/talk/talk --html page.html < report.md", report_path)]
      expect(verdict(reply_hook("Status: 1 working", records:, env: talk_env))).to eq :pass
    end
  end

  requirement "根拠の無い「確かめた」と報告の出し方の両方に当たると、reply は、1回に両方を並べて差し戻す" do
    it "両方を並べる" do
      result = reply_hook("wt のテストを確かめました。\nStatus: 1 working", runs: [], env: talk_env)
      expect(verdict(result)).to eq :block
      expect(reason(result)).to include(Reply::Evidence::NO_EVIDENCE, Reply::Answer::EVIDENCE_REQUEST, Reply::Answer::REWRITE_NOTE, Reply::Answer::REPORT_REQUEST)
    end
  end
end
