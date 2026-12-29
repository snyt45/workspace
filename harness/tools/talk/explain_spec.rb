require "cgi/escape"
require "json"
require "rbconfig"
require "timeout"
require "uri"
require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"
require_relative "markdown"
require_relative "page"

RSpec.part do
  let(:sandbox) { Sandbox.new }
  let(:claude_dir) { sandbox.folder("claude-fake") }
  let(:claude_bin) { sandbox.folder("claude-bin") }

  after do
    (@bridges || []).each { |pid| stop_bridge(pid) }
    pids.each { |pid| Process.kill("KILL", pid) rescue nil }
    sandbox.cleanup
  end

  EXPLAIN_FAKE_CDP = File.join(Sandbox::DOTFILES, "harness/tools/talk/fake_cdp.mjs")
  EXPLAIN_BRIDGE = File.join(Sandbox::DOTFILES, "harness/tools/talk/page_bridge.mjs")
  EXPLAIN_PAGE_SCRIPT = File.join(Sandbox::DOTFILES, "harness/tools/talk/comment_page.js")
  EXPLAIN_CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
  CLAUDE_ARGS = ["-p", "--safe-mode", "--strict-mcp-config", "--model", "sonnet", "--effort", "low", "--tools", "", "--output-format", "json"].freeze

  FAKE_CLAUDE = "#!#{RbConfig.ruby}\n" + <<~'RUBY'
    require "json"
    folder = ENV.fetch("FAKE_CLAUDE_DIR")
    prompt = STDIN.read
    entry = { "argv" => ARGV, "cwd" => Dir.pwd, "entries" => Dir.children("."), "prompt" => prompt, "pid" => Process.pid }
    File.open(File.join(folder, "calls"), "a") { |file| file.puts(JSON.generate(entry)) }
    slow_file = File.join(folder, "slow")
    slow = File.exist?(slow_file) ? File.read(slow_file).strip : nil
    if slow && (slow.empty? || (slow == "resume") == ARGV.include?("--resume"))
      sleep 30
      exit 0
    end
    if File.exist?(File.join(folder, "fail"))
      warn File.read(File.join(folder, "fail"))
      exit 1
    end
    if File.exist?(File.join(folder, "error"))
      print JSON.generate("type" => "result", "subtype" => "success", "is_error" => true, "result" => File.read(File.join(folder, "error")), "session_id" => "sess-1")
      exit 0
    end
    answer_file = ARGV.include?("--resume") && File.exist?(File.join(folder, "follow")) ? File.join(folder, "follow") : File.join(folder, "answer")
    answer = File.exist?(answer_file) ? File.read(answer_file) : "答えです"
    print JSON.generate("type" => "result", "subtype" => "success", "is_error" => false, "result" => answer, "session_id" => "sess-1")
  RUBY

  before { sandbox.write("claude-bin/claude", FAKE_CLAUDE, executable: true) }

  def wait_for(seconds = 8) = Timeout.timeout(seconds) { sleep 0.02 until yield }

  def alive?(pid)
    Process.kill(0, pid)
    true
  rescue Errno::ESRCH
    false
  end

  def stop_bridge(pid)
    Process.kill("TERM", pid) rescue nil
    deadline = Time.now + 3
    loop do
      return if Process.wait(pid, Process::WNOHANG) || Time.now > deadline
      sleep 0.02
    end
    Process.kill("KILL", pid) rescue nil
    Process.wait(pid) rescue nil
  rescue Errno::ECHILD
    nil
  end

  def report(folder, name, markdown: "# 題 #{name}\n\n本文 #{name}\n", json_only: false)
    File.write(File.join(folder, "#{name}.json"), JSON.generate("title" => "題 #{name}", "body" => "本文 #{name}", "page" => "#{name}.html"))
    File.write(File.join(folder, "#{name}.html"), "<p>#{name}</p>")
    File.write(File.join(folder, "#{name}.md"), markdown) unless json_only
    "file://#{File.join(folder, "#{name}.html")}"
  end

  def start_bridge(folder, url, fake: sandbox.folder("fake-cdp"), env: {})
    env = {
      "FAKE_CDP_DIR" => fake,
      "FAKE_CDP_QUEUE" => File.join(fake, "queue"),
      "FAKE_CDP_URL" => url,
      "NODE_OPTIONS" => "--import=file://#{EXPLAIN_FAKE_CDP}",
      "FAKE_CLAUDE_DIR" => claude_dir,
      "PATH" => "#{claude_bin}:#{ENV.fetch('PATH')}",
      **env,
    }
    log_file = File.join(fake, "bridge.log")
    pid = spawn(env, "node", EXPLAIN_BRIDGE, "ws://127.0.0.1:1/devtools/browser/fake", folder, Talk::Markdown::MODULES, out: log_file, err: log_file, pgroup: true)
    (@bridges ||= []) << pid
    wait_for { bridge_log(fake).any? { it["method"] == "Page.addScriptToEvaluateOnNewDocument" } }
    [fake, pid]
  end

  def bridge_log(fake)
    file = File.join(fake, "log")
    File.exist?(file) ? File.readlines(file, chomp: true).map { JSON.parse(it) } : []
  end

  def emit_events(fake, *events)
    queue = File.join(fake, "queue")
    temporary = "#{queue}.tmp"
    File.write(temporary, events.map { "#{JSON.generate(it)}\n" }.join)
    File.rename(temporary, queue)
    wait_for { !File.exist?(queue) }
  end

  def context_event(id: 7, frame: "F1", session: "S1")
    { "method" => "Runtime.executionContextCreated", "sessionId" => session,
      "params" => { "context" => { "id" => id, "name" => "talk-comments", "auxData" => { "frameId" => frame, "isDefault" => false } } } }
  end

  def binding_event(message:, id: 7, session: "S1")
    { "method" => "Runtime.bindingCalled", "sessionId" => session,
      "params" => { "name" => "talkSend", "executionContextId" => id, "payload" => JSON.generate(message) } }
  end

  def navigated_event(url, frame: "F1", session: "S1")
    { "method" => "Page.frameNavigated", "sessionId" => session, "params" => { "frame" => { "id" => frame, "url" => url } } }
  end

  def attach_event(session:, url:)
    { "method" => "Target.attachedToTarget",
      "params" => { "sessionId" => session, "targetInfo" => { "type" => "page", "targetId" => "T2", "url" => url } } }
  end

  def detach_event(session:)
    { "method" => "Target.detachedFromTarget", "params" => { "sessionId" => session } }
  end

  def hash_event(url)
    { "method" => "Page.navigatedWithinDocument", "sessionId" => "S1", "params" => { "frameId" => "F1", "url" => url } }
  end

  def evaluate_messages(fake)
    bridge_log(fake).select { it["method"] == "Runtime.evaluate" }.map do |entry|
      expression = entry.dig("params", "expression")
      [JSON.parse(expression.delete_prefix("window.talkReceive(").delete_suffix(")")), entry.dig("params", "contextId")]
    end
  end

  def wait_for_evaluate(fake, count = 1)
    wait_for { evaluate_messages(fake).size >= count }
    evaluate_messages(fake)
  end

  def claude_calls
    file = File.join(claude_dir, "calls")
    File.exist?(file) ? File.readlines(file).map { JSON.parse(it) } : []
  end

  def wait_calls(count = 1) = wait_for { claude_calls.size >= count }
  def pids = claude_calls.map { it["pid"] }
  def write_claude(name, text) = File.write(File.join(claude_dir, name), text)

  def page_html(body = "本文の段落です。\n\n別の段落です。")
    Talk::Page.new(title: "題", body: body).render.html
  end

  def with_probe(html, scenario)
    libraries = <<~SCRIPTS
      <script>
      window.__sent = [];
      window.talkSend = (message) => { window.__sent.push(JSON.parse(message)); };
      #{File.read(EXPLAIN_PAGE_SCRIPT)}
      </script>
    SCRIPTS
    probe = <<~HTML
      #{libraries}
      <script>
      (() => {
        const report = (value) => { document.documentElement.dataset.result = encodeURIComponent(JSON.stringify(value)); };
        const find = (selector, text) => [...document.querySelectorAll(selector)].find((node) => node.textContent.includes(text));
        const buttonsIn = (root = document) => [...root.querySelectorAll(".tk-button")];
        const click = (label, root = document) => {
          const found = buttonsIn(root).find((node) => node.textContent === label);
          if (!found) throw new Error("no button: " + label);
          found.click();
        };
        const selectText = (element, from, to) => {
          const walker = document.createTreeWalker(element, NodeFilter.SHOW_TEXT);
          const node = walker.nextNode();
          const range = document.createRange();
          range.setStart(node, from);
          range.setEnd(node, to);
          const selection = getSelection();
          selection.removeAllRanges();
          selection.addRange(range);
          element.dispatchEvent(new MouseEvent("mouseup", { bubbles: true }));
        };
        const type = (field, text) => {
          field.innerText = text;
          field.dispatchEvent(new Event("input", { bubbles: true }));
        };
        try {
          #{scenario}
        } catch (error) {
          report({ __probeError: String(error && error.stack || error) });
        }
      })();
      </script></body>
    HTML
    html.sub("</body>") { probe }
  end

  def probe(html, scenario)
    file = sandbox.write("probe-#{@probe_count = (@probe_count || 0) + 1}.html", with_probe(html, scenario))
    dom = sandbox.run([EXPLAIN_CHROME, "--headless=new", "--user-data-dir=#{sandbox.folder('profile')}", "--no-first-run",
                       "--use-mock-keychain", "--virtual-time-budget=2000", "--dump-dom", "file://#{file}"]).stdout
    raw = dom[/data-result="([^"]*)"/, 1]
    raise "probe result missing: #{dom[-1500..]}" unless raw
    result = JSON.parse(URI.decode_www_form_component(CGI.unescapeHTML(raw)))
    raise "probe error: #{result['__probeError']}" if result.is_a?(Hash) && result["__probeError"]
    result
  end

  requirement "talk は、報告のページの文をマウスでなぞると、「Comment」のボタンの横に「Explain」のボタンを出す" do
    it "文を選ぶと、Bar にコメントと Explain のボタンが並ぶ" do
      result = probe(page_html, <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        report({ labels: buttonsIn(document.querySelector(".tk-bar")).map((node) => node.textContent) });
      JS
      expect(result["labels"]).to eq ["Comment", "Explain"]
    end
  end

  requirement "talk は、「Explain」を押すと、選んだ所のすぐ下に説明のカードを出し、選んだ文をページの外へ送る" do
    it "段落のすぐ下にカードを出し、explain を送る" do
      result = probe(page_html, <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        click("Explain");
        const card = paragraph.nextElementSibling;
        const sent = window.__sent.at(-1);
        report({ card: card?.classList.contains("tk-explain") ?? false, header: card?.querySelector("header b")?.textContent ?? null,
                 type: sent.type, quote: sent.quote, cardId: sent.cardId === card?.dataset.id });
      JS
      expect(result).to eq("card" => true, "header" => "Explain", "type" => "explain", "quote" => "本文の", "cardId" => true)
    end
  end

  requirement "talk は、答えを待つ間、カードに待っている事を出し、ページのスクロールと、ほかの所へのコメントをできるままにする" do
    it "待っている文を出し、別の段落にコメントを付けられる" do
      result = probe(page_html, <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        click("Explain");
        const card = document.querySelector(".tk-explain");
        const waiting = { status: card?.querySelector(".tk-status")?.textContent ?? null,
                          buttons: buttonsIn(card).map((node) => node.textContent) };
        const other = find("p", "別の段落");
        selectText(other, 0, 2);
        click("Comment");
        const commentField = other.nextElementSibling?.classList.contains("tk-card") && !other.nextElementSibling.classList.contains("tk-explain");
        report({ waiting, commentField, explains: document.querySelectorAll(".tk-explain").length });
      JS
      expect(result["waiting"]).to eq("status" => "答えを待っています…", "buttons" => ["Close"])
      expect(result["commentField"]).to be true
      expect(result["explains"]).to eq 1
    end
  end

  requirement "talk は、答えが届くと、Markdown の答えを、見出し・箇条書き・コードの形で、カードに出す" do
    it "見出し・箇条書き・コードをカードに出し、待っている文を消す" do
      result = probe(page_html, <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        click("Explain");
        const card = document.querySelector(".tk-explain");
        const cardId = window.__sent.at(-1).cardId;
        window.talkReceive({ type: "explain_answer", cardId, html: "<h2>見出し</h2><ul><li>一</li></ul><pre><code>x = 1</code></pre>", text: "## 見出し", canFollowUp: true });
        const answer = card.querySelector(".tk-answer");
        report({ heading: answer?.querySelector("h2")?.textContent ?? null, item: answer?.querySelector("li")?.textContent ?? null,
                 code: answer?.querySelector("pre code")?.textContent ?? null, waiting: card.querySelector(".tk-status") !== null,
                 buttons: buttonsIn(card).map((node) => node.textContent) });
      JS
      expect(result).to eq("heading" => "見出し", "item" => "一", "code" => "x = 1", "waiting" => false,
                           "buttons" => ["Ask more", "Comment", "Close"])
    end
  end

  requirement "talk は、答えに HTML のタグがある場合、タグを動かさず、文字として出す" do
    it "エスケープされたタグを文字として出し、要素にしない" do
      result = probe(page_html, <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        click("Explain");
        const card = document.querySelector(".tk-explain");
        const cardId = window.__sent.at(-1).cardId;
        window.talkReceive({ type: "explain_answer", cardId, html: "<p>&lt;b&gt;太字&lt;/b&gt;</p>", text: "<b>太字</b>", canFollowUp: true });
        const answer = card.querySelector(".tk-answer");
        report({ text: answer?.textContent ?? null, elements: answer?.querySelectorAll("b").length ?? -1 });
      JS
      expect(result).to eq("text" => "<b>太字</b>", "elements" => 0)
    end
  end

  requirement "talk は、カードの「Ask more」を押すと、質問を書く欄と「Ask」のボタンを出す" do
    it "質問の欄と Ask のボタンを出し、押すと質問を送る" do
      result = probe(page_html, <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        click("Explain");
        const card = document.querySelector(".tk-explain");
        const cardId = window.__sent.at(-1).cardId;
        window.talkReceive({ type: "explain_answer", cardId, html: "<p>一つ目</p>", text: "一つ目", canFollowUp: true });
        click("Ask more", card);
        const field = card.querySelector(".tk-field");
        const labels = buttonsIn(card).map((node) => node.textContent);
        type(field, "もっと詳しく");
        click("Ask", card);
        const sent = window.__sent.at(-1);
        report({ field: Boolean(field), labels, type: sent.type, question: sent.question, cardId: sent.cardId === card.dataset.id });
      JS
      expect(result).to eq("field" => true, "labels" => ["Ask", "Close"], "type" => "explain_ask", "question" => "もっと詳しく", "cardId" => true)
    end
  end

  requirement "talk は、カードの「Ask」を押すと、質問を送り、答えが届くと、前の答えの下に足す" do
    it "二つ目の答えを、質問と一緒に前の答えの下へ足す" do
      result = probe(page_html, <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        click("Explain");
        const card = document.querySelector(".tk-explain");
        const cardId = window.__sent.at(-1).cardId;
        window.talkReceive({ type: "explain_answer", cardId, html: "<p>一つ目</p>", text: "一つ目", canFollowUp: true });
        click("Ask more", card);
        type(card.querySelector(".tk-field"), "もっと詳しく");
        click("Ask", card);
        const waiting = card.querySelector(".tk-status")?.textContent ?? null;
        window.talkReceive({ type: "explain_answer", cardId, html: "<p>二つ目</p>", text: "二つ目", canFollowUp: true });
        report({ waiting, answers: [...card.querySelectorAll(".tk-answer")].map((node) => node.textContent),
                 question: card.querySelector(".tk-question")?.textContent ?? null });
      JS
      expect(result).to eq("waiting" => "答えを待っています…", "answers" => %w[一つ目 二つ目], "question" => "✦ もっと詳しく")
    end
  end

  requirement "talk は、カードの「Comment」を押すと、選んだ所に、最後の答えを引いた文の入ったコメントの欄を出す" do
    it "最後の答えを引いた文を入れたコメントの欄を、選んだ段落の下に出す" do
      result = probe(page_html, <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        click("Explain");
        const explain = document.querySelector(".tk-explain");
        const cardId = window.__sent.at(-1).cardId;
        window.talkReceive({ type: "explain_answer", cardId, html: "<p>最初の答え</p>", text: "最初の答え", canFollowUp: true });
        click("Ask more", explain);
        type(explain.querySelector(".tk-field"), "もう一つの質問");
        click("Ask", explain);
        window.talkReceive({ type: "explain_answer", cardId, html: "<p>最後の答え</p>", text: "最後の答え", canFollowUp: true });
        click("Comment", explain);
        const comment = [...document.querySelectorAll(".tk-card")].find((node) => !node.classList.contains("tk-explain"));
        const field = comment?.querySelector(".tk-field");
        const saved = window.__sent.filter((message) => message.type === "save").at(-1)?.comments.find((entry) => entry.text.startsWith("説明「最後の答え」について: "));
        const float = document.querySelector(".tk-float");
        const count = float && !float.hidden ? float.querySelector(".tk-pill b")?.textContent ?? null : null;
        float?.querySelector(".tk-pill")?.click();
        const item = document.querySelector(".tk-item");
        report({ after: explain.nextElementSibling === comment, field: field?.textContent ?? null, focused: document.activeElement === field,
                 saved: saved?.text ?? null, count,
                 itemQuote: item?.querySelector(".tk-quote")?.textContent ?? null,
                 itemText: item?.querySelector(".tk-text")?.textContent ?? null });
      JS
      expect(result["after"]).to be true
      expect(result["field"]).to eq "説明「最後の答え」について: "
      expect(result["focused"]).to be true
      expect(result["saved"]).to eq "説明「最後の答え」について: "
      expect(result["count"]).to eq "1"
      expect(result["itemQuote"]).to eq "本文の"
      expect(result["itemText"]).to eq "説明「最後の答え」について: "
    end
  end

  requirement "talk は、カードの「Close」を押すと、カードを消し、ページの外へ閉じる合図を送る" do
    it "カードを消し、close_explain を送る" do
      result = probe(page_html, <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        click("Explain");
        const card = document.querySelector(".tk-explain");
        const cardId = card.dataset.id;
        click("Close", card);
        const sent = window.__sent.at(-1);
        report({ cards: document.querySelectorAll(".tk-explain").length, type: sent.type, same: sent.cardId === cardId });
      JS
      expect(result).to eq("cards" => 0, "type" => "close_explain", "same" => true)
    end
  end

  requirement "talk は、説明の答えが失敗した場合、カードに理由を1行で出し、続けて聞くボタンを出さない" do
    it "理由を1行で出し、閉じるボタンだけを残す" do
      result = probe(page_html, <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        click("Explain");
        const card = document.querySelector(".tk-explain");
        const cardId = window.__sent.at(-1).cardId;
        window.talkReceive({ type: "explain_error", cardId, reason: "claude が見つかりません", canFollowUp: false });
        report({ reason: card.querySelector(".tk-error")?.textContent ?? null, waiting: card.querySelector(".tk-status") !== null,
                 buttons: buttonsIn(card).map((node) => node.textContent) });
      JS
      expect(result).to eq("reason" => "claude が見つかりません", "waiting" => false, "buttons" => ["Close"])
    end
  end

  requirement "talk は、報告のページに、説明のためのキーボードのショートカットを足さない" do
    it "キーを押しても説明のカードは開かず、ページの外へも送らない" do
      result = probe(page_html, <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        const before = window.__sent.length;
        for (const key of [",", "k", "e", "E"]) paragraph.dispatchEvent(new KeyboardEvent("keydown", { key, bubbles: true }));
        report({ explains: document.querySelectorAll(".tk-explain").length, sent: window.__sent.slice(before) });
      JS
      expect(result).to eq("explains" => 0, "sent" => [])
    end
  end

  requirement "talk は、説明を頼むと、選んだ文と報告の全文を、道具を渡さない引数で空のフォルダの claude に渡す" do
    it "claude の引数と渡す文と動くフォルダを見て、答えをページへ渡す" do
      folder = sandbox.folder("report")
      url = report(folder, "first", markdown: "# 題 first\n\n本文の全文です。\n")
      write_claude("answer", "## 見出し\n\n- 一\n\n```ruby\nx = 1\n```\n\n**太字**")
      fake, = start_bridge(folder, url)
      emit_events(fake, context_event, binding_event(message: { type: "explain", cardId: "k1", quote: "選んだ文" }))
      wait_calls
      call = claude_calls.first
      expect(call["argv"]).to eq CLAUDE_ARGS
      expect(call["cwd"]).not_to eq folder
      expect(call["entries"]).to eq []
      expect(call["prompt"]).to include("選んだ文", "# 題 first", "本文の全文です。")
      message, context_id = wait_for_evaluate(fake).first
      expect(context_id).to eq 7
      expect(message).to include("type" => "explain_answer", "cardId" => "k1", "text" => "## 見出し\n\n- 一\n\n```ruby\nx = 1\n```\n\n**太字**", "canFollowUp" => true)
      expect(message["html"]).to include("<h2>見出し</h2>", "<ul>", "<li>一</li>", "<pre><code", "x = 1", "<strong>太字</strong>")
      expect(JSON.generate(message)).not_to include("sess-1")
    end
  end

  requirement "talk は、報告の .md が無い場合、JSON の題と本文を、説明の claude に渡す" do
    it "隣に .md が無い報告は、JSON の題と本文を渡す" do
      folder = sandbox.folder("report")
      url = report(folder, "first", json_only: true)
      fake, = start_bridge(folder, url)
      emit_events(fake, context_event, binding_event(message: { type: "explain", cardId: "k1", quote: "選んだ文" }))
      wait_calls
      expect(claude_calls.first["prompt"]).to include("# 題 first\n\n本文 first")
    end
  end

  requirement "talk は、報告の全文が6万字を超える場合、頭から6万字までを渡し、途中で切った事を書き添える" do
    it "超える時だけ頭から6万字に切って書き添え、ちょうどの時は切らない" do
      folder = sandbox.folder("report")
      long = report(folder, "long", markdown: "あ" * 60001)
      exact = report(folder, "exact", markdown: "い" * 60000)
      fake, = start_bridge(folder, long)
      emit_events(fake, context_event, binding_event(message: { type: "explain", cardId: "k1", quote: "選んだ文" }))
      wait_calls
      prompt = claude_calls.first["prompt"]
      expect(prompt).to include("# 報告\n\n#{"あ" * 60000}\n...（ここで切った）")
      expect(prompt).not_to include("あ" * 60001)
      emit_events(fake, navigated_event(exact), context_event(id: 8), binding_event(id: 8, message: { type: "explain", cardId: "k2", quote: "選んだ文" }))
      wait_calls(2)
      second = claude_calls.last["prompt"]
      expect(second).to include("# 報告\n\n#{"い" * 60000}")
      expect(second).not_to include("い" * 60001, "ここで切った")
    end
  end

  requirement "talk は、claude に渡す文に、報告に無い事を聞かれたら報告には無いと伝え想像で埋めない決まりを書く" do
    it "報告に無い事を聞かれた時の決まりを、渡す文に入れる" do
      folder = sandbox.folder("report")
      url = report(folder, "first")
      fake, = start_bridge(folder, url)
      emit_events(fake, context_event, binding_event(message: { type: "explain", cardId: "k1", quote: "選んだ文" }))
      wait_calls
      expect(claude_calls.first["prompt"]).to include("報告に書かれていない事を聞かれたら、報告には無いと伝え、想像で埋めない")
    end
  end

  requirement "talk は、説明の答えの HTML のタグを、タグとして動かさず、文字としてページへ渡す" do
    it "答えのタグをエスケープした HTML をページへ渡す" do
      folder = sandbox.folder("report")
      url = report(folder, "first")
      write_claude("answer", "<b>太字</b> & <script>x</script>")
      fake, = start_bridge(folder, url)
      emit_events(fake, context_event, binding_event(message: { type: "explain", cardId: "k1", quote: "選んだ文" }))
      message, = wait_for_evaluate(fake).first
      expect(message["html"]).to include("&lt;b&gt;太字&lt;/b&gt;", "&amp;", "&lt;script&gt;x&lt;/script&gt;")
      expect(message["html"]).not_to include("<b>", "<script>")
    end
  end

  requirement "talk は、続けて聞くと、前の会話の番号を --resume で同じ claude に渡し、答えを返す" do
    it "二回目は --resume を付け、質問だけを渡す" do
      folder = sandbox.folder("report")
      url = report(folder, "first")
      write_claude("answer", "一つ目の答え")
      write_claude("follow", "二つ目の答え")
      fake, = start_bridge(folder, url)
      emit_events(fake, context_event, binding_event(message: { type: "explain", cardId: "k1", quote: "選んだ文" }))
      wait_for_evaluate(fake)
      emit_events(fake, binding_event(message: { type: "explain_ask", cardId: "k1", question: "もっと詳しく" }))
      wait_calls(2)
      second = claude_calls.last
      expect(second["argv"]).to eq CLAUDE_ARGS + ["--resume", "sess-1"]
      expect(second["prompt"]).to eq "もっと詳しく"
      messages = wait_for_evaluate(fake, 2)
      expect(messages.last.first).to include("type" => "explain_answer", "cardId" => "k1", "text" => "二つ目の答え")
      expect(messages.last.first).not_to have_key("sessionId")
    end
  end

  requirement "talk は、カードの「Close」で待っている claude を止め、答えをページへ渡さない" do
    it "閉じる合図で動いている claude を止め、何も送らない" do
      folder = sandbox.folder("report")
      url = report(folder, "first")
      write_claude("slow", "")
      fake, = start_bridge(folder, url)
      emit_events(fake, context_event, binding_event(message: { type: "explain", cardId: "k1", quote: "選んだ文" }))
      wait_calls
      pid = claude_calls.first["pid"]
      expect(alive?(pid)).to be true
      emit_events(fake, binding_event(message: { type: "close_explain", cardId: "k1" }))
      wait_for { !alive?(pid) }
      sleep 0.3
      expect(evaluate_messages(fake)).to eq []
    end
  end

  requirement "talk は、120秒たっても答えが来ない場合、claude を止め、カードに時間切れである事を出す" do
    it "時間切れの理由を1行で返し、claude を止める" do
      folder = sandbox.folder("report")
      url = report(folder, "first")
      write_claude("slow", "")
      fake, = start_bridge(folder, url, env: { "TALK_EXPLAIN_TIMEOUT_MS" => "1500" })
      emit_events(fake, context_event, binding_event(message: { type: "explain", cardId: "k1", quote: "選んだ文" }))
      wait_calls
      pid = claude_calls.first["pid"]
      message, = wait_for_evaluate(fake).first
      expect(message).to eq("type" => "explain_error", "cardId" => "k1", "reason" => "時間切れになりました", "canFollowUp" => false)
      wait_for { !alive?(pid) }
    end
  end

  requirement "talk は、claude が見つからない場合、カードに理由を1行で出す" do
    it "PATH に claude が無ければ、見つからない理由を返す" do
      folder = sandbox.folder("report")
      url = report(folder, "first")
      empty_bin = sandbox.folder("empty-bin")
      File.symlink(`which node`.chomp, File.join(empty_bin, "node"))
      fake, = start_bridge(folder, url, env: { "PATH" => empty_bin })
      emit_events(fake, context_event, binding_event(message: { type: "explain", cardId: "k1", quote: "選んだ文" }))
      message, = wait_for_evaluate(fake).first
      expect(message).to eq("type" => "explain_error", "cardId" => "k1", "reason" => "claude が見つかりません", "canFollowUp" => false)
    end
  end

  requirement "talk は、claude が失敗した場合、カードに理由を1行で出す" do
    it "終了コードが0でなければ、出力の最初の1行を理由にする" do
      folder = sandbox.folder("report")
      url = report(folder, "first")
      write_claude("fail", "Error: boom\nsecond line")
      fake, = start_bridge(folder, url)
      emit_events(fake, context_event, binding_event(message: { type: "explain", cardId: "k1", quote: "選んだ文" }))
      message, = wait_for_evaluate(fake).first
      expect(message).to eq("type" => "explain_error", "cardId" => "k1", "reason" => "claude が失敗しました: Error: boom", "canFollowUp" => false)
    end

    it "is_error の答えも、結果の最初の1行を理由にする" do
      folder = sandbox.folder("report")
      url = report(folder, "first")
      write_claude("error", "bad thing\nmore")
      fake, = start_bridge(folder, url)
      emit_events(fake, context_event, binding_event(message: { type: "explain", cardId: "k1", quote: "選んだ文" }))
      message, = wait_for_evaluate(fake).first
      expect(message).to eq("type" => "explain_error", "cardId" => "k1", "reason" => "claude が失敗しました: bad thing", "canFollowUp" => false)
    end
  end

  requirement "talk は、外のサイトへ移った後にページから説明か続けて聞くが届いても、捨てて、claude を動かさず、動いている会話も止める" do
    it "外へ移ったら動いている claude を止め、新しい文脈から届いた説明と続けて聞くを捨てる" do
      folder = sandbox.folder("report")
      url = report(folder, "first")
      write_claude("slow", "")
      fake, = start_bridge(folder, url)
      emit_events(fake, context_event, binding_event(message: { type: "explain", cardId: "k1", quote: "選んだ文" }))
      wait_calls
      pid = claude_calls.first["pid"]
      expect(alive?(pid)).to be true
      emit_events(fake, navigated_event("https://example.com/"), context_event(id: 8),
                  binding_event(id: 8, message: { type: "explain", cardId: "k2", quote: "外の文" }),
                  binding_event(id: 8, message: { type: "explain_ask", cardId: "k1", question: "続き" }))
      wait_for { !alive?(pid) }
      sleep 0.3
      expect(claude_calls.size).to eq 1
      expect(evaluate_messages(fake)).to eq []
    end
  end

  requirement "talk は、今のページが報告のページでない間は、説明の claude を動かさない" do
    it "外のページから届いた説明と続けて聞くでは、claude を起こさない" do
      folder = sandbox.folder("report")
      report(folder, "first")
      fake, = start_bridge(folder, "https://example.com/page.html")
      emit_events(fake, context_event, binding_event(message: { type: "explain", cardId: "k1", quote: "選んだ文" }),
                  binding_event(message: { type: "explain_ask", cardId: "k1", question: "続き" }))
      sleep 0.4
      expect(claude_calls).to eq []
      expect(evaluate_messages(fake)).to eq []
    end
  end

  requirement "talk は、左のページを別の報告に替えると、動いている claude を止め、前の会話を忘れ、替えた先の報告の全文を渡す" do
    it "替えると止めて会話を忘れ、次の説明には替えた先の .md を渡す" do
      folder = sandbox.folder("report")
      first = report(folder, "first", markdown: "# 題 first\n\n最初の報告の本文です。\n")
      second = report(folder, "second", markdown: "# 題 second\n\n次の報告の本文です。\n")
      write_claude("answer", "答え")
      fake, = start_bridge(folder, first)
      emit_events(fake, context_event, binding_event(message: { type: "explain", cardId: "k1", quote: "最初の文" }))
      wait_for_evaluate(fake)
      write_claude("slow", "")
      emit_events(fake, binding_event(message: { type: "explain", cardId: "k2", quote: "別の文" }))
      wait_calls(2)
      slow_pid = claude_calls.last["pid"]
      emit_events(fake, navigated_event(second), context_event(id: 8))
      wait_for { !alive?(slow_pid) }
      File.delete(File.join(claude_dir, "slow"))
      emit_events(fake, binding_event(id: 8, message: { type: "explain_ask", cardId: "k1", question: "続きを聞く" }))
      expect(wait_for_evaluate(fake, 2).last.first).to include("type" => "explain_error", "cardId" => "k1", "reason" => "前の会話がありません")
      expect(claude_calls.size).to eq 2
      emit_events(fake, binding_event(id: 8, message: { type: "explain", cardId: "k3", quote: "次の文", url: first }))
      wait_calls(3)
      prompt = claude_calls.last["prompt"]
      expect(prompt).to include("# 題 second", "次の報告の本文です。")
      expect(prompt).not_to include("最初の報告の本文です。")
      messages = wait_for_evaluate(fake, 3)
      expect(messages.last.first).to include("type" => "explain_answer", "cardId" => "k3")
    end
  end

  requirement "talk は、ページの # だけが替わった時は、説明の claude を止めない" do
    it "hash だけの移動では、動いている claude を止めない" do
      folder = sandbox.folder("report")
      url = report(folder, "first")
      write_claude("slow", "")
      fake, = start_bridge(folder, url)
      emit_events(fake, context_event, binding_event(message: { type: "explain", cardId: "k1", quote: "選んだ文" }))
      wait_calls
      pid = claude_calls.first["pid"]
      emit_events(fake, hash_event("#{url}#talk-question-1"))
      sleep 0.3
      expect(alive?(pid)).to be true
      emit_events(fake, binding_event(message: { type: "close_explain", cardId: "k1" }))
      wait_for { !alive?(pid) }
    end
  end

  requirement "talk は、窓を閉じると、動いている claude を全部止めて終わる" do
    it "動いている2つの claude を、プロセスが止まる時に全部止める" do
      folder = sandbox.folder("report")
      url = report(folder, "first")
      write_claude("slow", "")
      fake, bridge = start_bridge(folder, url)
      emit_events(fake, context_event, binding_event(message: { type: "explain", cardId: "k1", quote: "一つ目" }),
                  binding_event(message: { type: "explain", cardId: "k2", quote: "二つ目" }))
      wait_calls(2)
      running = pids
      expect(running.all? { alive?(it) }).to be true
      Process.kill("TERM", bridge)
      stop_bridge(bridge)
      wait_for { running.none? { alive?(it) } }
      expect(running.none? { alive?(it) }).to be true
    end

    it "SIGHUP がプロセスグループに届いても、動いている claude を止める" do
      folder = sandbox.folder("report")
      url = report(folder, "first")
      write_claude("slow", "")
      fake, bridge = start_bridge(folder, url)
      emit_events(fake, context_event, binding_event(message: { type: "explain", cardId: "k1", quote: "選んだ文" }))
      wait_calls
      running = pids
      expect(running.all? { alive?(it) }).to be true
      Process.kill("HUP", -bridge)
      stop_bridge(bridge)
      wait_for { running.none? { alive?(it) } }
      expect(running.none? { alive?(it) }).to be true
    end
  end

  requirement "talk は、2つのタブで説明を頼むと、それぞれの答えを頼んだタブへ返す" do
    it "別のタブから読み込みが届いても、答えは頼んだタブの文脈へ返す" do
      folder = sandbox.folder("report")
      url = report(folder, "first")
      fake, = start_bridge(folder, url)
      emit_events(fake, context_event, attach_event(session: "S2", url: url))
      wait_for { bridge_log(fake).any? { it["method"] == "Page.addScriptToEvaluateOnNewDocument" && it["sessionId"] == "S2" } }
      emit_events(fake, context_event(id: 9, session: "S2"),
                  binding_event(message: { type: "explain", cardId: "k1", quote: "一つ目" }),
                  binding_event(id: 9, session: "S2", message: { type: "load" }),
                  binding_event(id: 9, session: "S2", message: { type: "explain", cardId: "k2", quote: "二つ目" }))
      wait_for { evaluate_messages(fake).count { it.first["type"] == "explain_answer" } >= 2 }
      answers = evaluate_messages(fake).select { it.first["type"] == "explain_answer" }.to_h { |message, context| [message["cardId"], context] }
      expect(answers).to eq("k1" => 7, "k2" => 9)
    end
  end

  requirement "talk は、別のタブが移動するか閉じても、今のページの説明の claude を止めない" do
    it "別のタブの移動と切り離しでは、報告のタブの claude を止めない" do
      folder = sandbox.folder("report")
      url = report(folder, "first")
      second = report(folder, "second")
      write_claude("slow", "")
      fake, = start_bridge(folder, url)
      emit_events(fake, context_event, attach_event(session: "S2", url: url))
      wait_for { bridge_log(fake).any? { it["method"] == "Page.addScriptToEvaluateOnNewDocument" && it["sessionId"] == "S2" } }
      emit_events(fake, context_event(id: 9, session: "S2"), binding_event(message: { type: "explain", cardId: "k1", quote: "選んだ文" }))
      wait_calls
      pid = claude_calls.first["pid"]
      emit_events(fake, navigated_event(second, session: "S2"), detach_event(session: "S2"))
      sleep 0.3
      expect(alive?(pid)).to be true
      emit_events(fake, binding_event(message: { type: "close_explain", cardId: "k1" }))
      wait_for { !alive?(pid) }
    end
  end

  requirement "talk は、会話の無いカードで続けて聞かれても、カードに理由を1行で返す" do
    it "会話の無いカードの続けて聞くには、前の会話が無い理由を返す" do
      folder = sandbox.folder("report")
      url = report(folder, "first")
      fake, = start_bridge(folder, url)
      emit_events(fake, context_event, binding_event(message: { type: "explain_ask", cardId: "k1", question: "もっと詳しく" }))
      message, context_id = wait_for_evaluate(fake).first
      expect([message, context_id]).to eq([{ "type" => "explain_error", "cardId" => "k1", "reason" => "前の会話がありません", "canFollowUp" => false }, 7])
      expect(claude_calls).to eq []
    end

    it "最初の答えが失敗した後に続けて聞かれても、前の会話が無い理由を返す" do
      folder = sandbox.folder("report")
      url = report(folder, "first")
      write_claude("fail", "Error: boom")
      fake, = start_bridge(folder, url)
      emit_events(fake, context_event, binding_event(message: { type: "explain", cardId: "k1", quote: "選んだ文" }))
      wait_for_evaluate(fake)
      emit_events(fake, binding_event(message: { type: "explain_ask", cardId: "k1", question: "もっと詳しく" }))
      message, = wait_for_evaluate(fake, 2).last
      expect(message).to eq("type" => "explain_error", "cardId" => "k1", "reason" => "前の会話がありません", "canFollowUp" => false)
    end
  end

  requirement "talk は、報告を読めない場合、claude を動かさず、カードに理由を1行で返す" do
    it "壊れた JSON と .md の無い報告では、読めない理由を返す" do
      folder = sandbox.folder("report")
      File.write(File.join(folder, "broken.json"), "{")
      File.write(File.join(folder, "broken.html"), "<p>broken</p>")
      url = "file://#{File.join(folder, 'broken.html')}"
      fake, = start_bridge(folder, url)
      emit_events(fake, context_event, binding_event(message: { type: "explain", cardId: "k1", quote: "選んだ文" }))
      message, = wait_for_evaluate(fake).first
      expect(message["type"]).to eq "explain_error"
      expect(message["cardId"]).to eq "k1"
      expect(message["reason"]).to start_with("報告を読めません")
      expect(message["reason"]).not_to include("\n")
      expect(message["canFollowUp"]).to be false
      sleep 0.3
      expect(claude_calls).to eq []
    end
  end
end
