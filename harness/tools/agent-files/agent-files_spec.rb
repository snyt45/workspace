require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"

RSpec.part do
  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }
  after { Array(@tmp_dirs).each { FileUtils.rm_rf(it) } }

  let(:state) { sandbox.folder("state") }
  let(:work) { sandbox.folder("work") }
  let(:history_file) { File.join(state, "reads.tsv") }
  let(:reads) { File.join(state, "reads") }
  let(:talk_root) { sandbox.path("talk") }
  let(:agent_files_bin) { File.join(Sandbox::DOTFILES, "harness/tools/agent-files/agent-files") }
  let(:fake_network) { File.join(Sandbox::DOTFILES, "harness/tools/agent-files/fake_network.mjs") }

  before do
    { "plan-b.txt" => "# 案B\n", "note.md" => "# 本文\n",
      "page.html" => "<style>p{}</style><h1>見出し</h1>\n<p>本文</p>\n" }
      .each { sandbox.write("work/#{it.first}", it.last) }
  end

  def run_agent_files(*args, env: {}, input: nil)
    full_env = { "XDG_STATE_HOME" => state, "TALK_ROOT" => talk_root, "HC_TERMINAL_ID" => nil, "COLUMNS" => "120" }.merge(env)
    sandbox.run([agent_files_bin, *args], env: full_env, chdir: work, input:)
  end

  def reply(message) = run_agent_files("from-reply", input: JSON.generate("last_assistant_message" => message))
  def history = File.exist?(history_file) ? File.readlines(history_file, chomp: true).map { it.split("\t", -1) } : []

  def tmp_folder
    (@tmp_dirs ||= []) << File.realpath(Dir.mktmpdir("agent-files-test-", "/tmp"))
    @tmp_dirs.last
  end

  requirement "/tmp の下のファイルを add すると、agent-files は、写しを作り、足し直すと古い写しを消す" do
    it "写しのパスを表示して元を消しても読め、足し直すと新しい写しだけを残す" do
      source = File.join(tmp_folder, "report.txt")
      File.write(source, "# 1版\n")
      first = run_agent_files("add", source, "報告")
      copy = first.stdout.chomp
      expect(copy).to start_with("#{reads}/").and end_with("-report.txt")
      expect(history.first[3]).to eq copy
      expect(history.first[4]).to eq source
      File.write(source, "# 2版\n")
      new_copy = run_agent_files("add", source, "報告").stdout.chomp
      expect(new_copy).not_to eq copy
      expect(Dir.children(reads)).to eq [File.basename(new_copy)]
      File.delete(source)
      expect(File.read(new_copy)).to eq "# 2版\n"
    end
  end

  requirement "Markdown を add すると、agent-files は、talk の報告の本文と同じ描き方の HTML を1枚写す" do
    it "報告のページと同じ CSS で見出し・表・色付きのコードを描き、題を見出しにせず、外へ通信せずに外を読まない決まりを入れる" do
      sandbox.write("requests", "")
      markdown = "# 見本\n\n本文の1行と[資料](https://docs.example.com/a)。\n\n## 節\n\n| 列 | 中身 |\n|---|---|\n| 一 | 二 |\n\n```ruby\ndef a = 1\n```\n"
      sandbox.write("work/page.md", markdown)
      files = Dir.children(work).sort
      env = { "NODE_OPTIONS" => "--import=file://#{fake_network}", "FAKE_NETWORK_LOG" => sandbox.path("requests") }
      copy = run_agent_files("add", "page.md", "<b>&", env:).stdout.chomp
      html = File.read(copy)
      expect(copy).to start_with("#{reads}/").and end_with("-page.html")
      expect(html).to include(File.read(File.join(Sandbox::DOTFILES, "harness/tools/talk/style.css")), '<div class="talk-body">')
      expect(html).to include("<h1>見本</h1>", "<h2>節</h2>", "<table>", '<span style="color:var(--code-token-keyword)">def</span>',
                              'href="https://docs.example.com/a"', ">資料<")
      expect(html).to include("<title>&lt;b&gt;&amp;</title>")
      expect(html).not_to include('<h1 class="talk-title">', "<main>")
      expect(html.scan("<h1").size).to eq 1
      expect(html).to include(%(<meta http-equiv="Content-Security-Policy" content="default-src 'none';))
      expect(sandbox.read("requests")).to eq ""
      expect(Dir.children(work).sort).to eq files
    end
  end

  requirement "別々のファイルを同時に足しても、agent-files は、行も写しも1つも失わない" do
    it "add と from-reply で10個を同時に足すと、写しを作る Markdown 5つと作らない文書5つの行と写しが全部残る" do
      files = (1..10).map { sandbox.write("work/n#{it}.#{it.odd? ? 'md' : 'txt'}", "# 題#{it}\n本文\n") }
      runs = files.each_with_index.map do |file, index|
        Thread.new do
          if index.even?
            run_agent_files("add", file, "題#{index + 1}")
          else
            reply(file)
          end
        end
      end.map(&:value)
      expect(runs.map(&:exit_code)).to all(eq 0)
      expect(history.map { it[4] }).to match_array(files)
      expect(history.map { it[3] }).to all(satisfy { File.file?(it) })
      copied = history.select { it[3] != it[4] }
      expect(copied.size).to eq 5
      expect(Dir.children(reads)).to match_array(copied.map { File.basename(it[3]) })
      expect(Dir.children(state).grep(/\.tmp\z/)).to be_empty
    end
  end

  requirement "返事のファイルを足すのに失敗しても、agent-files は、残りを足し、失敗を標準エラーに1行出す" do
    it "読めないファイルの後ろのファイルは足され、標準エラーは1行になる" do
      bad = sandbox.write("work/bad.md", "# 題\n")
      File.chmod(0o000, bad)
      good = sandbox.path("work/plan-b.txt")
      result = reply("#{bad}\n#{good}")
      expect(result.exit_code).to eq 0
      expect(result.stdout).to eq ""
      expect(result.stderr.lines.size).to eq 1
      expect(history.map { it[4] }).to eq [good]
    end
  end

  requirement "返事の絶対パスの行を、agent-files は、from-reply で題を決めて履歴に足す" do
    it "素の行と - の行とバッククォートの行を足し、Markdown は見出し、HTML は title、ほかはファイル名を題にする" do
      sandbox.write("work/plan-a.txt", "# 案A\n")
      sandbox.write("work/titled.html", "<title> 設計の  案 </title><p>本文</p>")
      plan_a = sandbox.path("work/plan-a.txt")
      note = sandbox.path("work/note.md")
      page = sandbox.path("work/page.html")
      titled = sandbox.path("work/titled.html")
      result = reply("結果です。\n#{plan_a}\n- #{note}\n`#{page}`\n#{titled}")
      expect(result.stdout).to eq ""
      expect(result.stderr).to eq ""
      expect(history.map { it[1] }).to eq %w[- - - -]
      expect(history.map { it[2] }).to eq ["plan-a.txt", "本文", "page.html", "設計の 案"]
      expect(history.map { it[4] }).to eq [plan_a, note, page, titled]
      expect(history[1][3]).to start_with("#{reads}/").and end_with("-note.html")
    end
  end
end
