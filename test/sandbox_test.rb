require "minitest/autorun"
require_relative "support/sandbox"

describe "Sandbox のホームと後始末" do
  let(:sandbox) { Sandbox.new }
  let(:names) { Sandbox::HOME_FOLDERS.keys }

  it "作ると HOME と XDG_* が一時フォルダの下を指し、子プロセスも受け継ぎ、env: で渡した値が優先される。cleanup で元の値に戻り、フォルダは消える" do
    before = names.to_h { [it, ENV[it]] }
    root = sandbox.root
    names.each { assert ENV[it].start_with?(root), "#{it}=#{ENV[it]}" }
    assert_equal ENV["HOME"], sandbox.run(["/bin/sh", "-c", "printf %s \"$HOME\""]).stdout
    assert_equal "/x", sandbox.run(["/bin/sh", "-c", "printf %s \"$HOME\""], env: { "HOME" => "/x" }).stdout
    sandbox.cleanup
    assert_equal before, names.to_h { [it, ENV[it]] }
    refute File.exist?(root)
  end

  it "cleanup は、一時フォルダの名前を引数に持つプロセスと、TERM を無視するプロセスを止める" do
    pid = Process.spawn(RbConfig.ruby, "-e", 'trap("TERM", "IGNORE"); sleep', sandbox.root, [:out, :err] => File::NULL)
    sleep 0.3
    sandbox.cleanup
    Process.wait(pid)
    assert_nil((Process.kill(0, pid) rescue nil))
  end

  it "cleanup は、一時フォルダのファイルを開いたままのプロセスを止める" do
    file = sandbox.write("held.txt", "x")
    pid = Process.spawn(RbConfig.ruby, "-e", "f = File.open(ARGV[0]); sleep", file, [:out, :err] => File::NULL)
    sleep 0.3
    Process.detach(pid)
    sandbox.cleanup
    sleep 0.3
    assert_nil((Process.kill(0, pid) rescue nil))
  end
end
