require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"
require_relative "cli"

RSpec.part do
  let(:world) { Sandbox.new }
  after { world.cleanup }

  def reply_hook(reply, stop_hook_active: false, records: [], env: {})
    world.write("transcript.jsonl", records.map { "#{JSON.generate(it)}\n" }.join)
    input = { transcript_path: world.path("transcript.jsonl"), last_assistant_message: reply }
    input[:stop_hook_active] = true if stop_hook_active
    world.run_ruby(File.join(Sandbox::DOTFILES, "harness/guardrails/hook"), "reply", input: input.to_json, env:)
  end

  def talk_env(where: "dots / lead", space: "dots", terminal: "T-lead")
    world.folder("talk", space) if space
    labels = JSON.generate("labels" => { "where" => where, "herdr.space" => "sp1" })
    world.fake_command("hc", replies: { "get #{terminal} --json" => labels, "get #{terminal}" => labels })
    world.fake_command("herdr-app", replies: { "ls" => JSON.generate("spaces" => [{ "id" => "sp1", "name" => space }]) })
    { "TALK_ROOT" => world.path("talk"), "HC_TERMINAL_ID" => terminal }
  end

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
  def report_names = Dir.children(world.path("talk/dots")).grep(/\A\d{8}-\d{6}\.json\z/).sort
  def reports = report_names.map { JSON.parse(world.read("talk/dots/#{it}")) }

  requirement "リードの返事に報告の形が書かれていると、reply は、報告の窓へ1件書く" do
    it "題の行から最後までを書く" do
      reply = "前置きの文。\n# 一覧の並び\n新しい作業: 並び\n\n一覧を日付の新しい順に並べました。\n"
      result = reply_hook(reply, env: talk_env)
      expect(verdict(result)).to eq :pass
      expect(reports.size).to eq 1
      report = reports.first
      expect(report).to include("title" => "一覧の並び", "topic" => "並び", "body" => "一覧を日付の新しい順に並べました。")
      expect(world.read("talk/dots/#{report_names.first.sub('.json', '.md')}")).to start_with("# 一覧の並び\n作業: 並び\n")
    end
  end

  requirement "talk が報告を断ると、reply は、断った理由を出して1回だけ差し戻す" do
    it "理由を出して差し戻す" do
      result = reply_hook("# 一覧の並び\n作業: 無い作業\n", env: talk_env)
      expect(verdict(result)).to eq :block
      expect(reason(result)).to include("無い作業", Reply::Answer::REPORT_REQUEST)
      expect(report_names).to eq []
    end

    it "差し戻した直後は知らせて通す" do
      result = reply_hook("# 一覧の並び\n作業: 無い作業\n", stop_hook_active: true, env: talk_env)
      expect(verdict(result)).to eq :notify
      expect(result.output).to include("無い作業")
      expect(report_names).to eq []
    end
  end

  requirement "リードが報告の無い質問で終わると、reply は、返事に報告の形で書くよう差し戻す" do
    it "？で終わる" do
      result = reply_hook("どちらにします？", env: talk_env)
      expect(verdict(result)).to eq :block
      expect(reason(result)).to include(Reply::Answer::REPORT_REQUEST, Reply::Report::QUESTION_LINE)
      expect(reason(result)).not_to include("guardrails/reply の指摘で直す")
    end

    it "差し戻した直後は知らせて通す" do
      result = reply_hook("どちらにします？", stop_hook_active: true, env: talk_env)
      expect(verdict(result)).to eq :notify
      expect(result.output).to include(Reply::Report::QUESTION_LINE)
    end
  end
end
