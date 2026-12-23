require "json"
require "rbconfig"
require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"
require_relative "scripts/page_checker"

RSpec.part do
  WRITE_DOC = File.join(Sandbox::DOTFILES, "harness/skills/write-doc")
  SCRIPTS = File.join(WRITE_DOC, "scripts")
  PROMPTS = File.join(WRITE_DOC, "prompts")
  WORKFLOWS = File.join(WRITE_DOC, "workflows")
  CHECK_LINE = /\A(ok|ng)  (\S+)  (\d+) ≤ (\d+)(?:  「(.*)」)?\z/
  Check = Data.define(:ok, :value, :limit, :seen)
  PAGE_URL = "https://example.test/artifact/abc" # workflow_runner.mjs が返す値
  STOP_QUOTE = "止まった所"
  ORDER_QUOTE = "後ろの答え"
  REASON = "的外れ" # workflow_runner.mjs の直し役が、直さなかった理由として返す値
  READER_ANSWER = { page_read: true, sections: [], stops: [{ kind: "stop", quote: "q", why: "w" }], findings: [{ kind: "order", quote: "a", why: "c" }] }

  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

  def checks(run)
    lines = run.stdout.force_encoding("UTF-8").lines(chomp: true)
    lines.filter_map { CHECK_LINE.match(it) }.to_h { [it[2], Check.new(ok: it[1] == "ok", value: it[3].to_i, limit: it[4].to_i, seen: it[5].to_s)] }
  end

  def brief_labels = checks(brief("")).keys
  def quality_phrases = checks(brief(""))[brief_labels.last].seen.split(" / ")
  def quality = quality_phrases.join("、") + "\n"
  def questions(count) = (1..count).map { "#{it}. 問い#{it}（手がかり）\n" }.join
  PAGE_READ, PAGE_NUMBERS, PAGE_CHARS = PageChecker::LIMITS.keys

  def check(script, file, text) = sandbox.run_ruby(File.join(SCRIPTS, script), sandbox.write(file, text))
  def brief(text) = check("brief_check.rb", "brief.md", text)
  def page(html) = check("page_check.rb", "page.html", html)
  def stopped(run) = checks(run).reject { |_, found| found.ok }.keys.sort

  def reader_script(body)
    sandbox.write("bin/reader", "#!#{RbConfig.ruby}\n#{body}", executable: true)
    sandbox.write("answer", JSON.generate(READER_ANSWER))
  end

  def read_reviews(values)
    sandbox.run_ruby(File.join(SCRIPTS, "read_reviews.rb"), input: JSON.generate(values), env: { "READ_REVIEWS_COMMAND" => "reader", "READ_REVIEWS_SECONDS" => "5" })
  end

  def document(body = "# 本文の行\n") = { "文書のファイル" => sandbox.write("draft.md", body), "モデル" => "haiku" }

  def workflow(scenario, file = "write-doc.js")
    run = sandbox.run(["node", File.join(WRITE_DOC, "workflow_runner.mjs"), File.join(WORKFLOWS, file), scenario])
    raise run.stderr unless run.success?
    run.json
  end

  def readers_input(scenario) = JSON.parse(workflow(scenario).dig("prompts", "run-readers")[/^- 入力: (\{.*\})$/, 1])

  requirement "write-doc は、依頼文の問いが上限を超えるか、手がかりの無い問いがあると止める" do
    it "番号付きの行だけを問いと数え、手がかりの括弧か「例」が無い問いを見た物に出す" do
      count, bare_label = brief_labels
      limit = checks(brief(questions(1) + quality))[count].limit
      miscounted = "### 2. 見出し\n- 3. 箇条\n  2. 入れ子の問い（手がかり）\n1. 例を挙げる問い: 例\n" + quality
      bare = brief("1. 問い（手がかり）\n2. 何と言えるか\n" + quality)
      full = brief(questions(limit) + quality)
      over = brief(questions(limit + 1) + quality)

      expect(checks(brief(miscounted))[count].value).to eq 2
      expect([full, over, bare].map { [stopped(it), it.exit_code] }).to eq [[[], 0], [[count], 1], [[bare_label], 1]]
      expect(checks(bare)[bare_label].seen).to eq "何と言えるか"
    end
  end

  requirement "write-doc は、依頼文に品質の指示が1つでも欠けると止め、欠けた方を出す" do
    it "片方だけの依頼文を止め、欠けた指示を見た物に出す" do
      quality_label = brief_labels.last
      first, second = quality_phrases
      run = brief(questions(1) + "#{first}、…\n")
      expect(stopped(run)).to eq [quality_label]
      expect(checks(run)[quality_label].seen).to eq second
    end
  end

  requirement "write-doc は、ページの最初の文に読点が2つ以上あると止め、見た文を出す" do
    it "文を。！？で切り、括弧の中では切らず、h1 の直後の段から取る" do
      expect(stopped(page("<h1>題</h1><p>答えは、これです。</p>"))).to eq []
      run = page("<p>前置き、日付、など</p><h1>題</h1><p>A、（B。C）「D。」、E。F、G、H。</p>")
      expect(stopped(run)).to eq [PAGE_READ]
      expect(checks(run)[PAGE_READ].seen).to eq "A、（B。C）「D。」、E。"
    end
  end

  requirement "write-doc は、ページの結論に数字が3つ以上あると止め、見た数字を出す" do
    it "結論の段を見出しか100字以上の段から取り、名前の一部の数字を数えない" do
      numbers = "63 行で 157 回、107 個。"
      headed = page("<h1>題</h1><p>導入 9</p><h2>結論</h2><p>#{numbers}</p><ul><li>名は 4store と ipv4 と 7ms</li></ul><h2>細部</h2><p>1 2 3 4</p>")
      headless = page("<h1>題</h1><p>短い 1 2 3</p><p>#{'あ' * 100}。#{numbers}</p>")
      expect(checks(headed)[PAGE_NUMBERS].seen).to eq "63 157 107"
      expect([headed, headless].map { stopped(it) }).to eq [[PAGE_NUMBERS]] * 2
      expect(checks(page("<h1>題</h1><h2>結論</h2><p>4store-web を呼ぶ。</p>"))[PAGE_NUMBERS].value).to eq 0
    end
  end

  requirement "write-doc は、ページの本文が gold の字数を超えると止める" do
    it "style・空白・題名を数えず、上限を超える本文を止める" do
      counted = checks(page("<style>p{}</style><h1>題名は数えない</h1><p>あ い\nう</p><table><tr><td>え</td></tr></table>"))[PAGE_CHARS]
      long = page("<h1>題</h1><p>#{'あ' * (PageChecker::LIMITS[PAGE_CHARS] + 1)}</p>")
      expect(counted.value).to eq 4
      expect([stopped(long), long.exit_code]).to eq [[PAGE_CHARS], 1]
    end
  end

  requirement "write-doc は、検査のスクリプトにファイルを渡さないと、使い方を出して失敗する" do
    it "brief_check と page_check が、使い方の1行を出して 1 で終わる" do
      runs = %w[brief_check page_check].map { sandbox.run_ruby(File.join(SCRIPTS, "#{it}.rb")) }
      expect(runs.map { [it.stdout, it.exit_code] }).to eq [["", 1]] * 2
      expect(runs.first.stderr).not_to be_empty
      expect(runs.last.stderr).to eq "#{PageChecker::USAGE_LINE}\n"
    end
  end

  requirement "write-doc は、2人の読み手の答えと指摘の数を返し、読み手には役と値と文書だけを渡す" do
    it "文書型は指示と値と本文を渡し、ページ型は style と script を外して渡す" do
      reader_script("File.open(File.join(__dir__, '..', 'seen'), 'a') { it.print STDIN.read }\nprint File.read(File.join(__dir__, '..', 'answer'))\n")
      values = document.merge("この文書の読み手" => "レビューする人", "節ごとの問い" => "- 何を守るか")
      result = read_reviews(values).json
      seen = sandbox.read("seen")

      expect([result["count"], result.dig("fresh_eyes", "stops", 0, "quote"), result.dig("examples_order", "findings", 0, "quote")]).to eq [2, "q", "a"]
      expect(["# 本文の行", "レビューする人", "- 何を守るか"].reject { seen.include?(it) }).to eq []
      expect(seen).not_to include values["文書のファイル"]

      html = sandbox.write("page.html", "<style>.hidden{}</style><p>ページの本文</p><script>secret()</script>")
      read_reviews({ "ページのファイル" => html, "ページが答える問い" => "何か", "モデル" => "haiku" })
      page_seen = sandbox.read("seen").delete_prefix(seen)
      expect(page_seen).to include("ページの本文", "何か")
      expect(page_seen).not_to include(".hidden", "secret()")
    end
  end

  requirement "write-doc は、2人目の読み手に、実例の無い所と順番の悪い所だけを返させ、言い換えや呼び名は返させない" do
    it "答えの形の kind を example と order に絞り、指示で言葉の指摘を禁じる" do
      sandbox.fake_command("claude", replies: { "-p" => JSON.generate(READER_ANSWER) })
      sandbox.run_ruby(File.join(SCRIPTS, "read_reviews.rb"), input: JSON.generate(document), env: { "READ_REVIEWS_SECONDS" => "5" })
      schemas = sandbox.calls("claude").map { JSON.parse(it[it.index("--json-schema") + 1]) }
      finding = schemas.filter_map { it.dig("properties", "findings", "items") }.first

      expect([finding["required"], finding.dig("properties", "kind", "enum")]).to eq [%w[kind quote why], %w[example order]]
      expect(File.read(File.join(PROMPTS, "review-examples-order.md"))).to match(/^- 言葉の言い換えや呼び名は返さない/)
    end
  end

  requirement "write-doc は、2人目の読み手に、初見の読み手と同じ問いと、文書の読み手を渡す" do
    it "2人の入力の両方に、問いと読み手が入る" do
      reader_script("File.write(File.join(__dir__, '..', \"seen-\#{$$}\"), STDIN.read)\nprint File.read(File.join(__dir__, '..', 'answer'))\n")
      read_reviews(document.merge("この文書の読み手" => "レビューする人", "節ごとの問い" => "- 何を守るか"))
      seen = Dir[sandbox.path("seen-*")].map { File.read(it) }

      expect(seen.size).to eq 2
      expect(seen).to all(include("レビューする人", "- 何を守るか"))
    end
  end

  requirement "write-doc は、直し役に、実例は事実の中から足して作らせず、順番は並びを変えて直させる" do
    it "直し方の指示に3つがあり、構成を変えてよい指摘に order が入り、word の節は無い" do
      rules = File.read(File.join(PROMPTS, "fix-findings.md"))

      expect(rules).to match(/^  - example は、.*事実.*中の実例を、引用された所の近くに足す/)
      expect(rules).to match(/^  - example に合う実例が事実の中に無ければ、実例を作らず、unfixed に理由を入れる/)
      expect(rules).to match(/^  - order は、文・段落・節の並びを変えて直す/)
      expect(rules).to include "shape と order の指摘がある所だけ"
      expect(rules).not_to include "word"
    end
  end

  requirement "write-doc は、日本語として不自然な言葉を、直し役に文書全体を読んで直させる" do
    it "指摘された所のほかも読んで直す行が、直し方の指示にある" do
      expect(File.read(File.join(PROMPTS, "fix-findings.md"))).to match(/^- 指摘された所のほかに、.*全体を.*読み、日本語として不自然な所.*直す$/)
    end
  end

  requirement "write-doc は、読み手の入力が JSON でないか、文書とモデルが無いと、何も出さずに失敗する" do
    it "6通りの壊れた入力で、read_reviews: を付けて失敗する" do
      inputs = ["", "not json", { "モデル" => "haiku" }, { "モデル" => "haiku", "ページのファイル" => "/no/such/file" },
                { "モデル" => "haiku", "文書のファイル" => sandbox.write("empty.md", "") }, document.except("モデル")]
      runs = inputs.map do |input|
        sandbox.run_ruby(File.join(SCRIPTS, "read_reviews.rb"), input: input.is_a?(String) ? input : JSON.generate(input), env: { "READ_REVIEWS_COMMAND" => "false" })
      end
      expect(runs.map { [it.success?, it.stdout, it.stderr.include?("read_reviews:")] }).to eq [[false, "", true]] * 6
    end
  end

  requirement "write-doc は、読めなかった読み手を1回だけ読み直し、2回とも読めなければ null を返す" do
    it "壊れた答え・読めなかった答え・オブジェクトでない答えを、2回ずつ呼んで null にする" do
      replies = ["not-json", JSON.generate(READER_ANSWER.merge(page_read: false)), '{"structured_output":[1]}']
      outcomes = replies.map do |reply|
        sandbox.fake_command("reader", replies: { "" => reply })
        before = sandbox.calls("reader").size
        result = read_reviews(document).json
        [result["fresh_eyes"], result["examples_order"], result["count"], sandbox.calls("reader").size - before]
      end
      expect(outcomes).to eq [[nil, nil, 0, 4]] * 3
    end
  end

  requirement "write-doc は、形の違う答えが1回目だけなら、読み直した答えを使う" do
    it "1回目に {} を返す読み手が、2回目の答えで数に入る" do
      reader_script(<<~RUBY)
        require "digest"
        mark = File.join(__dir__, "tried-\#{Digest::MD5.hexdigest(STDIN.read)}")
        if File.exist?(mark) then print File.read(File.join(__dir__, "..", "answer")) else File.write(mark, ""); print "{}" end
      RUBY
      expect(read_reviews(document).json["count"]).to eq 2
    end
  end

  requirement "write-doc は、2人の読み手を並べて走らせる" do
    it "片方が終わるのを待たずに、もう片方が始まる" do
      reader_script(<<~RUBY)
        File.write(File.join(__dir__, "started-\#{$$}"), "")
        40.times { Dir[File.join(__dir__, "started-*")].size >= 2 ? (print File.read(File.join(__dir__, "..", "answer")); exit) : sleep(0.1) }
        exit 1
      RUBY
      result = read_reviews(document).json
      expect([result["errors"], result["count"]]).to eq [[], 2]
    end
  end

  requirement "write-doc は、読み手を会話も道具も届かない claude で、指定のモデルと形で呼ぶ" do
    it "セッションを残さず、道具を空にし、モデルと答えの形を渡す" do
      sandbox.fake_command("claude", replies: { "-p" => JSON.generate(READER_ANSWER) })
      run = sandbox.run_ruby(File.join(SCRIPTS, "read_reviews.rb"), input: JSON.generate(document.merge("モデル" => "sonnet")), env: { "READ_REVIEWS_SECONDS" => "5" })
      calls = sandbox.calls("claude")

      expect(run.success?).to be(true), run.stderr
      expect(calls.size).to eq 2
      calls.each do |argv|
        expect(argv).to include("--safe-mode", "--no-session-persistence")
        expect(argv.each_cons(2).to_a).to include(["--model", "sonnet"], ["--tools", ""])
        expect(JSON.parse(argv[argv.index("--json-schema") + 1])["required"]).to include("page_read")
      end
    end
  end

  requirement "write-doc は、ページと文書で、決まった順の流れで書き、読ませ、直す" do
    it "ページは書く・初見レビュー・直す、文書と pr は事実を集める所から進む" do
      expect(workflow("readable")["phases"]).to eq ["Draft", "Fresh Eyes", "Polish"]
      expect(workflow("document")["phases"]).to eq ["Gather", "Draft", "Fresh Eyes", "Polish"]
      pr = workflow("pr", "pr.js")
      expect(pr["phases"]).to eq ["Write Doc", "Gather", "Draft", "Fresh Eyes", "Polish", "One Pager"]
      expect(pr.dig("result", "onePage")).to eq "/tmp/one.md"
    end

    it "どの役にも、会話の依頼がもう動いていることを伝える同じ1行から渡す" do
      openings = %w[readable document].flat_map { workflow(it)["prompts"].values }.map { it.lines.first }

      expect(openings.uniq.size).to eq 1
      expect(openings.first).to include "会話の依頼", "もう動いて", "下の指示をこなすことが依頼を進める"
    end
  end

  requirement "write-doc は、骨組みの節に事実を渡した時は、事実を集めない" do
    it "事実を渡した時だけ、集める役の指示が無い" do
      expect([workflow("document_with_facts")["prompts"]["gather-facts"], workflow("document")["prompts"]["gather-facts"]].map(&:nil?)).to eq [true, false]
    end
  end

  requirement "write-doc は、読み手を走らせる役を、models.read のモデルで動かし、指定が無ければ haiku で動かす" do
    it "動かす" do
      expect(workflow("document").dig("models", "run-readers")).to eq "haiku"
      expect(workflow("document_with_model").dig("models", "run-readers")).to eq "sonnet"
    end
  end

  requirement "write-doc は、読み手にファイルと問いとモデルを渡し、直し役に URL かファイルを渡す" do
    it "ページ型と文書型で、読み手の入力と直し役の指示が変わり、models.read が優先する" do
      expect(readers_input("readable")).to eq({ "ページのファイル" => "/tmp/page.html", "ページが答える問い" => "何を選ぶか", "モデル" => "haiku" })
      expect(readers_input("document")).to eq({ "文書のファイル" => "/tmp/draft.md", "この文書の読み手" => "議題", "節ごとの問い" => "- 問題: 困りごとを言う\n- 案: 案を言う", "モデル" => "haiku" })
      expect(readers_input("document_with_model")["モデル"]).to eq "sonnet"
      expect(workflow("readable").dig("prompts", "polish-page")).to include PAGE_URL
      expect(workflow("document").dig("prompts", "polish-document")).to include "/tmp/draft.md"
    end
  end

  requirement "write-doc は、読み手を走らせる指示のコマンドで、シェルが展開する文字も入力のまま届ける" do
    it "指示の中のコマンドを bash で打ち、入力が展開されずに読み手へ届く" do
      question = "- $HOME と `echo x` と $(echo y) を守るか"
      input = JSON.generate(readers_input("document").merge("文書のファイル" => sandbox.write("draft.md", "# 下書き\n"), "節ごとの問い" => question))
      command = File.read(File.join(PROMPTS, "run-readers.md"))[/^```\n(.*?)^```/m, 1]
        .sub("~/.claude/skills/write-doc/scripts/read_reviews.rb", File.join(SCRIPTS, "read_reviews.rb")).sub("（入力）") { input }
      sandbox.write("answer", JSON.generate(READER_ANSWER.merge(stops: [], findings: [])))
      run = sandbox.run(["bash", "-c", command], env: { "READ_REVIEWS_COMMAND" => "cat >> #{sandbox.path('seen')}; cat #{sandbox.path('answer')}" })

      expect([run.success?, run.stderr, run.json["tool"]]).to eq [true, "", "read_reviews"]
      expect(sandbox.read("seen")).to include question
    end
  end

  requirement "write-doc は、読み手の結果が使えないと、1回だけやり直して読めなかった扱いで最後まで進む" do
    it "壊れた出力・null・指摘の数違い・別の道具の出力を、2回呼んで fresh_eyes_failed にする" do
      outcomes = %w[broken_runner null_runner document_wrong_count document_wrong_tool].map do |scenario|
        found = workflow(scenario)
        [found.dig("calls", "run-readers"), found.dig("result", "fresh_eyes_failed"), found.dig("result", "fresh_eyes", "stops")]
      end
      expect(outcomes.map { it.first(2) }).to eq [[2, true]] * 4
      expect(outcomes.last.last).to eq []
      expect(workflow("null_runner").dig("result", "url")).to eq PAGE_URL
    end
  end

  requirement "write-doc は、片方の読み手だけ読めなかった時、もう片方の指摘を直し役に渡す" do
    it "どちらか一方が null でも、残った指摘を渡し、両方 null なら指摘を渡さない" do
      partial = { "only_examples_order_failed" => ["stop"], "only_read_failed" => ["order"] }
      partial.each do |scenario, kinds|
        found = workflow(scenario)
        expect([found.dig("result", "fresh_eyes_failed"), found.dig("result", "fresh_eyes", "stops").map { it["kind"] }]).to eq [true, kinds]
        expect(found.dig("prompts", "polish-page")).to include(kinds == ["stop"] ? STOP_QUOTE : ORDER_QUOTE)
      end
      both = workflow("unreadable")
      expect([both.dig("result", "fresh_eyes_failed"), both.dig("result", "fresh_eyes", "stops")]).to eq [true, []]
      expect(both.dig("prompts", "polish-page")).not_to include ORDER_QUOTE
    end
  end

  requirement "write-doc は、読み手の指摘を順に直し役に渡し、直した番号と直さなかった番号を返させる" do
    it "2人の指摘を順に渡し、直し役の答えの形に fixed と unfixed を要る物にする" do
      found = workflow("document")
      polish = found.dig("prompts", "polish-document")
      expect(polish.index(STOP_QUOTE)).to be < polish.index(ORDER_QUOTE)
      expect(found.dig("result", "fresh_eyes", "stops").map { it["kind"] }).to eq %w[stop order]
      required = [found.dig("schemas", "polish-document", "required"), workflow("readable").dig("schemas", "polish-page", "required")]
      expect(required.map { (it & %w[fixed unfixed]).size }).to eq [2, 2]
    end
  end

  requirement "write-doc は、直さなかった指摘と、どちらにも入れなかった指摘を、left と数に残す" do
    it "理由つきで left に入れ、落とされた番号を unaccounted に出す" do
      partly = workflow("document_partly_fixed")["result"]
      dropped = workflow("document_dropped")["result"]

      expect(partly["left"].grep(/#{REASON}/)).not_to be_empty
      expect(partly["left"]).to include("下書きの残り", "直しの残り")
      expect(partly["findings"]).to eq({ "total" => 2, "fixed" => 1, "unfixed" => 1, "unaccounted" => [] })
      expect(dropped.dig("findings", "unaccounted")).to eq [2]
      expect(dropped["left"].grep(/#{ORDER_QUOTE}/)).not_to be_empty
    end
  end

  requirement "write-doc は、初見の読み手に、問いごとの自分の答えと、答えを読み取った引用を返させ、答えられたかの真偽は返させない" do
    it "答えの形に answer・quote・missing を要る物にし、指示で引用できない問いの返し方を言う" do
      sandbox.fake_command("claude", replies: { "-p" => JSON.generate(READER_ANSWER) })
      sandbox.run_ruby(File.join(SCRIPTS, "read_reviews.rb"), input: JSON.generate(document), env: { "READ_REVIEWS_SECONDS" => "5" })
      schemas = sandbox.calls("claude").map { JSON.parse(it[it.index("--json-schema") + 1]) }
      section = schemas.filter_map { it.dig("properties", "sections", "items") }.first
      prompts = %w[document page].map { File.read(File.join(PROMPTS, "fresh-eyes-#{it}.md")) }

      expect([section["required"], section["properties"].keys]).to eq [%w[title answer quote missing]] * 2
      expect(prompts).to all(include("そのまま引用する", "answer と quote を空にし", "何が書いてあれば答えられたか"))
    end
  end

  requirement "write-doc は、直し役に問いごとの読み手の答えと引用を渡し、問いごとに3つの結果のどれかを返させる" do
    it "引用のある答えと、引用の無い問いの足りない物を渡し、answers を要る物にする" do
      found = workflow("document")
      page = workflow("readable")
      results = found.dig("schemas", "polish-document", "properties", "answers", "items", "properties", "result", "enum")

      expect(found.dig("prompts", "polish-document")).to include("問い1. 問題: 問題の答え（引用「問題の引用」）", "問い2. 案: 引用なし（答えるには: 案に要る事実）")
      expect(page.dig("prompts", "polish-page")).to include("問い1. 中心の問い", "何を選ぶか", "Aを選ぶ")
      expect(results).to eq %w[合っていた 直した 直さなかった]
      expect([found.dig("schemas", "polish-document", "required"), page.dig("schemas", "polish-page", "required")]).to all(include("answers"))
    end
  end

  requirement "write-doc は、直し役が直さなかった問いを理由と left に出し、合っていた問いと直した問いは出さない" do
    it "直さなかった問いだけを出し、指摘の数え方は変えない" do
      unfixed = workflow("document_question_unfixed")["result"]
      settled = workflow("document")["result"]

      expect(unfixed["left"].grep(/問い\d/)).to eq ["問い1「問題」: 材料に無い"]
      expect(settled["left"].grep(/問い\d/)).to eq []
      expect(unfixed["findings"]).to eq settled["findings"]
    end
  end

  requirement "write-doc は、返事の無い問いと、引用が空なのに合っていたとされた問いを、確かめられなかった物として left に出す" do
    it "返事の抜けた問い1と、引用の無い問い2を出す" do
      left = %w[document_question_silent document_question_unquoted].map { workflow(it).dig("result", "left").grep(/問い\d/) }

      expect(left.map(&:size)).to eq [1, 1]
      expect(left[0][0]).to start_with "問い1「問題」: 確かめられなかった"
      expect(left[1][0]).to start_with "問い2「案」: 確かめられなかった"
    end
  end

  requirement "write-doc は、読み手が飛ばした問いを直し役が合っていたとしたら、番号をずらさず left に出す" do
    it "問い1を抜いた読み手でも、問い2の番号を変えずに、問い1を left に出す" do
      found = workflow("document_question_skipped")

      expect(found.dig("prompts", "polish-document")).to include("問い1. 問題: 引用なし（答えるには: 読み手が答えを返さなかった）", "問い2. 案:")
      expect(found.dig("result", "left").grep(/問い\d/)).to eq ["問い1「問題」: 確かめられなかった（読み手の答え: 引用なし（答えるには: 読み手が答えを返さなかった））"]
    end
  end

  requirement "write-doc は、引用の無い答えも、直し役に渡す" do
    it "答えがあって引用が空の返事は、答えを残して渡す" do
      expect(workflow("document_question_guessed").dig("prompts", "polish-document")).to include "問い1. 問題: 引用なし（答え: 問題の答え）"
    end
  end

  requirement "write-doc は、直し役が空の文書を返すと、空のまま通さずに失敗する" do
    it "下書きのパスを出して失敗する" do
      expect { workflow("document_empty_polish") }.to raise_error(RuntimeError, %r{/tmp/draft.md})
    end
  end

  requirement "write-doc は、ページの書き役に、見出しを節の主張で書かせる" do
    it "見出しを節で読み手が知ることの1文で書くよう求め、依頼文の項目名をそのまま見出しにしないよう求める" do
      draft = File.read(File.join(PROMPTS, "draft-page.md"))
      expect(draft).to include "見出しは、その節で読み手が知ることを1文で書く"
      expect(draft).to include "依頼文の「出す物」の項目名をそのまま見出しにしない"
      expect(draft.lines.size).to be <= 16
    end
  end

  requirement "write-doc は、ページの書き役と直し役に、書く前と直す前に手本を読ませる" do
    it "手本のファイルを名指しし、書き役には合わせる所を、直し役には消さない物を言う" do
      draft, polish = %w[draft polish].map { File.read(File.join(PROMPTS, "#{it}-page.md")) }
      examples = Regexp.escape("~/.claude/skills/writing-rules/examples.md")
      expect(draft).to match(/^- 書く前に .*#{examples}.*を読んで、.*合わせる$/)
      expect(polish).to match(/^- 直す前に .*#{examples}.*を読む。.*直す時に消さない$/)
    end
  end

  requirement "write-doc は、好評だったページの形の手本を2つ、型・評価・効いたこと・骨組みをそろえて持つ" do
    it "2つの節に4つがそろい、URL と手元のパスが無い" do
      sections = File.read(File.join(Sandbox::DOTFILES, "harness/skills/writing-rules/examples.md")).split(/^## /)
      found = ["1列で、結論・表・実際に起きた例・手順の順に並べたページ", "題が問いで、冒頭が答えで、実際のコマンドと出力の枠で見せるページ"]
        .map { |title| sections.find { it.start_with?("#{title}\n") }.to_s }

      expect(found).to all(include("\n型: ", "\n読み手の評価:", "\n効いたこと: ", "\n```text\n"))
      expect(found.grep(%r{https?://|~/|/Users/})).to eq []
    end
  end

  requirement "write-doc は、workflow と指示の md が読ませる md を、全部置いておく" do
    it "workflow が名指す prompts と、prompts が指す prompts が、全部ある" do
      sources = Dir[File.join(WORKFLOWS, "*.js")].map { File.read(it) }
      named = sources.flat_map { |source| source.scan(/\bask\('([a-z-]+)'/) + source.scan(%r{prompts/([a-z-]+)\.md}) }.flatten
      pointed = Dir[File.join(PROMPTS, "*.md")].flat_map { File.read(it).scan(%r{write-doc/prompts/([a-z-]+)\.md}) }.flatten
      expect(named).not_to be_empty
      expect((named + pointed).uniq.reject { File.exist?(File.join(PROMPTS, "#{it}.md")) }).to eq []
    end
  end
end
