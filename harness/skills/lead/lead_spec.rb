require "json"
require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"

RSpec.part do
  PICK_NAME = File.join(Sandbox::DOTFILES, "harness/skills/lead/scripts/pick_name.rb")
  CHARACTERS = [
    { "name" => "ace", "role" => "lead" },
    { "name" => "moss", "role" => "worker" },
    { "name" => "fern", "role" => "worker" },
  ]
  TOOL = File.basename(PICK_NAME, ".rb")

  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

  def pick(role, used: [])
    sandbox.write(".config/herdr-app/mods/agent-cards/characters.json", { "characters" => CHARACTERS }.to_json)
    replies = { "ls" => terminals([]) }
    used.each { replies["ls --json --label name=#{it}"] = terminals([it]) }
    sandbox.fake_command("hc", replies:)
    sandbox.run_ruby(PICK_NAME, role, env: { "HOME" => sandbox.root })
  end

  def terminals(names) = { "terminals" => names.map { { "labels" => { "name" => it } } } }.to_json

  requirement "lead は、生きている端末の name ラベルに無い役の名前を返す" do
    it "使われていない名前を返す" do
      result = pick("worker", used: ["moss"])

      expect([result.exit_code, result.stdout, result.stderr]).to eq [0, "fern\n", ""]
    end
  end

  requirement "lead は、役が違う名前を返さない" do
    it "lead の名前を返す" do
      expect(pick("lead").stdout).to eq "ace\n"
    end
  end

  requirement "lead は、空きが無いと何も出さず 1 で終わる" do
    it "終わる" do
      result = pick("worker", used: %w[moss fern])

      expect([result.exit_code, result.stdout, result.stderr]).to eq [1, "", ""]
    end
  end

  requirement "lead は、hc の操作が失敗したら、失敗した操作を出して 1 で終わる" do
    it "hc ls の失敗を、空きが無い時と分けて出す" do
      sandbox.write(".config/herdr-app/mods/agent-cards/characters.json", { "characters" => CHARACTERS }.to_json)
      result = sandbox.run_ruby(PICK_NAME, "worker", env: { "HOME" => sandbox.root })

      expect([result.exit_code, result.stdout, result.stderr]).to eq [1, "", "pick_name: hc ls failed\n"]
    end
  end

  requirement "lead は、--help で使い方を出し、知らない役は 1 で終わる" do
    it "使い方を出して、知らない役を断る" do
      help = sandbox.run_ruby(PICK_NAME, "--help")
      wrong = sandbox.run_ruby(PICK_NAME, "boss")

      expect([help.exit_code, help.stderr]).to eq [0, ""]
      expect(help.stdout).to include(TOOL)
      expect([wrong.exit_code, wrong.stdout]).to eq [1, ""]
      expect(wrong.stderr).to include(TOOL)
    end
  end
end
