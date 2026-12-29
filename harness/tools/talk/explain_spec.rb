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

  def start_bridge(folder, url, fake: sandbox.folder("fake-cdp"))
    env = {
      "FAKE_CDP_DIR" => fake,
      "FAKE_CDP_QUEUE" => File.join(fake, "queue"),
      "FAKE_CDP_URL" => url,
      "NODE_OPTIONS" => "--import=file://#{EXPLAIN_FAKE_CDP}",
      "FAKE_CLAUDE_DIR" => claude_dir,
      "PATH" => "#{claude_bin}:#{ENV.fetch('PATH')}",
    }
    log_file = File.join(fake, "bridge.log")
    pid = spawn(env, "node", EXPLAIN_BRIDGE, "ws://127.0.0.1:1/devtools/browser/fake", folder, Talk::Markdown::MODULES, out: log_file, err: log_file, pgroup: true)
    (@bridges ||= []) << pid
    wait_for { bridge_log(fake).any? { it["method"] == "Page.addScriptToEvaluateOnNewDocument" } }
    fake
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

  requirement "talk は、説明を頼むと、選んだ文と報告の全文を、道具を渡さない引数で空のフォルダの claude に渡す" do
    it "claude の引数と渡す文と動くフォルダを見て、答えをページへ渡す" do
      folder = sandbox.folder("report")
      url = report(folder, "first", markdown: "# 題 first\n\n本文の全文です。\n")
      write_claude("answer", "## 見出し\n\n- 一\n\n```ruby\nx = 1\n```\n\n**太字**")
      fake = start_bridge(folder, url)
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

  requirement "talk は、続けて聞くと、前の会話の番号を --resume で同じ claude に渡し、答えを返す" do
    it "二回目は --resume を付け、質問だけを渡す" do
      folder = sandbox.folder("report")
      url = report(folder, "first")
      write_claude("answer", "一つ目の答え")
      write_claude("follow", "二つ目の答え")
      fake = start_bridge(folder, url)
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

  requirement "talk は、外のサイトへ移った後にページから説明か続けて聞くが届いても、捨てて、claude を動かさず、動いている会話も止める" do
    it "外へ移ったら動いている claude を止め、新しい文脈から届いた説明と続けて聞くを捨てる" do
      folder = sandbox.folder("report")
      url = report(folder, "first")
      write_claude("slow", "")
      fake = start_bridge(folder, url)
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

  requirement "talk は、報告を読めない場合、claude を動かさず、カードに理由を1行で返す" do
    it "壊れた JSON と .md の無い報告では、読めない理由を返す" do
      folder = sandbox.folder("report")
      File.write(File.join(folder, "broken.json"), "{")
      File.write(File.join(folder, "broken.html"), "<p>broken</p>")
      url = "file://#{File.join(folder, 'broken.html')}"
      fake = start_bridge(folder, url)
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
