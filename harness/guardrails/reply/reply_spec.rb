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
  def report_file(name, title) = world.write("talk/dots/#{name}.json", JSON.generate("title" => title))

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
  requirement "差し戻した直後にもう一度終えると、reply は、止めずに画面へ知らせるだけにする" do
    it "知らせて通す" do
      line = checked("mise run test", "ok wt 9/9")
      result = reply_hook(line, stop_hook_active: true)
      expect(verdict(result)).to eq :notify
      expect(result.output).to include(Reply::Evidence::MISMATCH, line)
    end
  end
  requirement "報告の窓を使う space のリードが talk を打たずに「Status: 」の行がある返事で終えると、reply は、talk で出すよう1回だけ差し戻す" do
    it "差し戻す" do
      result = reply_hook("作業を進めます。\nStatus: 1 working", runs: [], env: talk_env)
      expect(verdict(result)).to eq :block
      expect(reason(result)).to include(Reply::Answer::REPORT_REQUEST, Reply::Report::STATUS_LINE)
      expect(reason(result)).not_to include(Reply::Answer::REWRITE_NOTE)
    end
  end
  requirement "報告の窓を使う space のリードが talk を打たずに最後の行を「？」か「か。」で終えると、reply は、先に talk で出すよう1回だけ差し戻す" do
    it "？で終わる" do
      result = reply_hook("どちらにします？", runs: [], env: talk_env)
      expect(verdict(result)).to eq :block
      expect(reason(result)).to include(Reply::Answer::REPORT_REQUEST, Reply::Report::QUESTION_LINE)
    end
  end
  requirement "今の番（前の返事を終えてから今の返事まで）に talk を打っていれば、reply は、報告の出し方で差し戻さない" do
    it "今の番の talk を数える" do
      records = [user_input("次へ進めて"), *bash("talk", report_path)]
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
  end
  requirement "端末を調べられない場合、reply は、報告の出し方で差し戻さず、ほかの検査を続ける" do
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
  end
  requirement "talk が断るか報告の .json のパスが出ないと、reply は、打ったと数えない" do
    it "tool_result が失敗" do
      records = [user_input("出して"), *bash("talk", report_path, failed: true)]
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
  end
  requirement "今の番に talk で書いた報告の題が返事に無いと、reply は、会話にも報告を出すよう1回だけ差し戻す" do
    it "差し戻す" do
      path = report_file("20261229-120000", "一覧の並び")
      records = [user_input("報告して"), *bash("talk", path)]
      result = reply_hook("一覧を並べました。", records:, env: talk_env)
      expect(verdict(result)).to eq :block
      expect(reason(result)).to include(Reply::Answer::REPORT_REQUEST, Reply::Report::MISSING_TITLE, "一覧の並び")
    end
  end
  requirement "今の番に talk で書いた報告の題が返事にあると、reply は、報告の出し方で差し戻さない" do
    it "題がある" do
      path = report_file("20261229-120000", "一覧の並び")
      records = [user_input("報告して"), *bash("talk", path)]
      result = reply_hook("# 一覧の並び\n一覧を日付の新しい順に並べました。", records:, env: talk_env)
      expect(verdict(result)).to eq :pass
    end
  end
  requirement "今の番に書いた報告が置き換えられて残っていないと、reply は、残っている報告の題だけを求める" do
    it "残っている題だけを求める" do
      old_path = report_file("20261229-120000", "前の題")
      path = report_file("20261229-120500", "直した題")
      File.delete(old_path)
      records = [user_input("直して"), *bash("talk", old_path), *bash("talk --replace", path)]
      result = reply_hook("直しました。\n# 直した題", records:, env: talk_env)
      expect(verdict(result)).to eq :pass
    end
  end
  requirement "報告のファイルを読めないと、reply は、読めない報告の題を求めない" do
    it "ファイルが無い" do
      path = world.path("talk/dots/20261229-120000.json")
      records = [user_input("報告して"), *bash("talk", path)]
      expect(verdict(reply_hook("一覧を並べました。", records:, env: talk_env))).to eq :pass
    end
  end
end
