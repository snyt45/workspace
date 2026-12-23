require "minitest/autorun"
require_relative "../harness/test/sandbox"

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

  # 理由: 子プロセスが準備できたことを、固定の待ち時間でなく、パイプの1行で知る
  def spawn_ready(code, *args, env: {})
    reader, writer = IO.pipe
    pid = Process.spawn(env, RbConfig.ruby, "-e", "#{code}; $stdout.puts 'ready'; $stdout.flush; sleep", *args, out: writer, err: File::NULL)
    writer.close
    assert_equal "ready\n", reader.gets
    Process.detach(pid)
    pid
  end

  def gone?(pid) = 20.times.any? { Process.kill(0, pid) rescue (break true); sleep 0.1; false } == true

  it "cleanup は、一時フォルダの名前を引数に持つプロセスと、TERM を無視するプロセスを止める" do
    pid = spawn_ready('trap("TERM", "IGNORE")', sandbox.root)
    sandbox.cleanup
    assert gone?(pid)
  end

  it "cleanup は、一時フォルダの名前を引数に持たず、そこのファイルを開いたままのプロセスも止める" do
    file = sandbox.write("held.txt", "x")
    pid = spawn_ready('$held = File.open(ENV.fetch("HELD"))', env: { "HELD" => file })
    sandbox.cleanup
    assert gone?(pid)
  end
end
