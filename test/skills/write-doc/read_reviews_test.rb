require "minitest/autorun"
require "json"
require "open3"
require "tmpdir"

SCRIPT = File.expand_path("../../../harness/skills/write-doc/scripts/read_reviews.rb", __dir__)

describe "read_reviews.rb" do
  answer = { page_read: true, sections: [], stops: [{ kind: "stop", quote: "q", why: "w" }], words: [{ quote: "a", usual: "b", why: "c" }] }

  def run_reader(values, command)
    out, err, status = Open3.capture3({ "READ_REVIEWS_COMMAND" => command, "READ_REVIEWS_SECONDS" => "5" }, SCRIPT, stdin_data: "#{JSON.generate(values)}\n")
    raise err unless status.success?
    JSON.parse(out)
  end

  def document(dir, body = "# 本文の行\n")
    path = File.join(dir, "draft.md")
    File.write(path, body)
    { "文書のファイル" => path, "モデル" => "haiku" }
  end

  def answering(dir, value)
    File.write(File.join(dir, "answer"), JSON.generate(value))
    "cat #{dir}/answer"
  end

  it "2人の読み手の答えと指摘の数を返し、読み手には役の指示と渡した値とファイルの中身だけが届く" do
    Dir.mktmpdir do |dir|
      seen = File.join(dir, "seen")
      values = document(dir).merge("この文書の読み手" => "レビューする人", "節ごとの問い" => "- 何を守るか")
      result = run_reader(values, "cat >> #{seen}; #{answering(dir, answer)}")

      assert_equal 2, result["count"]
      assert_equal "q", result.dig("fresh_eyes", "stops", 0, "quote")
      assert_equal "a", result.dig("words", "words", 0, "quote")
      prompts = File.read(seen)
      ["文書を初めて読む人", "言葉を見る人", "# 本文の行", "レビューする人", "- 何を守るか"].each { assert_includes prompts, it }
      refute_includes prompts, values["文書のファイル"]
    end
  end

  it "ページは、ファイルの style と script を除いて渡す" do
    Dir.mktmpdir do |dir|
      seen = File.join(dir, "seen")
      page = File.join(dir, "page.html")
      File.write(page, "<style>.hidden{}</style><p>ページの本文</p><script>secret()</script>")
      run_reader({ "ページのファイル" => page, "ページが答える問い" => "何か", "モデル" => "haiku" }, "cat >> #{seen}; #{answering(dir, answer)}")

      prompts = File.read(seen)
      ["ページの本文", "ページを初めて読む人", "ページが答える問い:\n何か"].each { assert_includes prompts, it }
      refute_includes prompts, ".hidden"
      refute_includes prompts, "secret()"
    end
  end

  it "入力が JSON でない、読む文書が無いか空、モデルが無い時は、失敗で終わる" do
    Dir.mktmpdir do |dir|
      empty = File.join(dir, "empty.md")
      File.write(empty, "")
      inputs = [
        "",
        "not json",
        JSON.generate("モデル" => "haiku"),
        JSON.generate("モデル" => "haiku", "ページのファイル" => "/no/such/file"),
        JSON.generate("モデル" => "haiku", "文書のファイル" => empty),
        JSON.generate(document(dir).except("モデル")),
      ]
      inputs.each do |input|
        out, err, status = Open3.capture3({ "READ_REVIEWS_COMMAND" => "false" }, SCRIPT, stdin_data: input)

        refute status.success?, input.inspect
        assert_empty out
        assert_includes err, "read_reviews:"
      end
    end
  end

  it "読めなかった読み手は1回だけ読み直し、それでも読めなければ null を返す" do
    Dir.mktmpdir do |dir|
      tries = File.join(dir, "tries")
      result = run_reader(document(dir), "echo x >> #{tries}; echo not-json")

      assert_nil result["fresh_eyes"]
      assert_nil result["words"]
      assert_equal 0, result["count"]
      assert_equal 4, File.readlines(tries).size
    end
  end

  it "形は正しくても読めなかったと答えた読み手も、読み直して null を返す" do
    Dir.mktmpdir do |dir|
      tries = File.join(dir, "tries")
      result = run_reader(document(dir), "echo x >> #{tries}; #{answering(dir, answer.merge(page_read: false))}")

      assert_nil result["fresh_eyes"]
      assert_nil result["words"]
      assert_equal 4, File.readlines(tries).size
    end
  end

  it "形の違う答えは、読み直して通れば使う" do
    Dir.mktmpdir do |dir|
      answering(dir, answer)
      File.write(File.join(dir, "reader.sh"), "n=#{dir}/$(cat | grep -c 言葉を見る人)\nif mkdir $n 2>/dev/null; then echo '{}'; else cat #{dir}/answer; fi\n")
      result = run_reader(document(dir), "sh #{dir}/reader.sh")

      assert_equal 2, result["count"]
    end
  end

  it "答えが JSON のオブジェクトでなくても、落ちずに読み直し、null を返す" do
    Dir.mktmpdir do |dir|
      ['{"structured_output":null}', '{"structured_output":[1]}', '{"structured_output":3}'].each do |reply|
        result = run_reader(document(dir), "echo '#{reply}'")

        assert_nil result["fresh_eyes"], reply
        assert_nil result["words"], reply
        assert_equal 4, result["errors"].size, reply
      end
    end
  end

  it "2人の読み手は、並べて走る" do
    Dir.mktmpdir do |dir|
      answering(dir, answer)
      File.write(File.join(dir, "reader.sh"), "touch #{dir}/started-$$\nfor i in $(seq 40); do [ $(ls #{dir}/started-* | wc -l) -ge 2 ] && exec cat #{dir}/answer; sleep 0.1; done\nexit 1\n")
      result = run_reader(document(dir), "sh #{dir}/reader.sh")

      assert_empty result["errors"]
      assert_equal 2, result["count"]
    end
  end

  it "読み手は、会話も道具も届かない claude を、指定のモデルと形で呼ぶ" do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "answer"), JSON.generate(answer))
      File.write(File.join(dir, "claude"), "#!/bin/sh\nprintf '%s\\n' \"$@\" > #{dir}/args-$$\ncat > /dev/null\ncat #{dir}/answer\n")
      File.chmod(0o755, File.join(dir, "claude"))
      _, err, status = Open3.capture3({ "PATH" => "#{dir}:#{ENV["PATH"]}" }, SCRIPT, stdin_data: JSON.generate(document(dir).merge("モデル" => "sonnet")))

      assert status.success?, err
      calls = Dir[File.join(dir, "args-*")].map { File.read(it).split("\n", -1) }
      assert_equal 2, calls.size
      calls.each do |args|
        assert_equal ["-p", "--safe-mode", "--no-session-persistence", "--model", "sonnet", "--tools", "", "--output-format", "json", "--json-schema"], args[0, 10]
        assert_includes JSON.parse(args[10])["required"], "page_read"
      end
    end
  end
end
