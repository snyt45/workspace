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

  def run_agent_files(*args, input: nil)
    env = { "XDG_STATE_HOME" => state, "TALK_ROOT" => talk_root, "HC_TERMINAL_ID" => nil, "COLUMNS" => "120" }
    sandbox.run([agent_files_bin, *args], env:, chdir: work, input:)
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
end
