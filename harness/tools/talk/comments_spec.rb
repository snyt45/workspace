require "cgi/escape"
require "json"
require "timeout"
require "uri"
require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"
require_relative "markdown"
require_relative "page"

RSpec.part do
  let(:sandbox) { Sandbox.new }
  after do
    (@bridges || []).each do |pid|
      Process.kill("TERM", pid)
      Process.wait(pid)
    rescue Errno::ESRCH, Errno::ECHILD
      nil
    end
    (@ptys || []).each { |io| io.close unless io.closed? }
    sandbox.cleanup
  end

  FAKE_CDP = File.join(Sandbox::DOTFILES, "harness/tools/talk/fake_cdp.mjs")
  BRIDGE = File.join(Sandbox::DOTFILES, "harness/tools/talk/page_bridge.mjs")
  PAGE_SCRIPT = File.join(Sandbox::DOTFILES, "harness/tools/talk/comment_page.js")
  CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"

  def wait_for(seconds = 8)
    Timeout.timeout(seconds) { sleep 0.02 until yield }
  end

  def report_files(folder, name)
    File.write(File.join(folder, "#{name}.json"),
               JSON.generate("title" => name, "at" => "2026-12-29T11:00:00+09:00", "page" => "#{name}.html"))
    File.write(File.join(folder, "#{name}.html"), "<p>#{name}</p>")
    "file://#{File.join(folder, "#{name}.html")}"
  end

  def comments_file(folder, name) = File.join(folder, "#{name}.comments.json")
  def replies_file(folder, name) = File.join(folder, "#{name}.replies.json")

  def start_bridge(folder, url, fake: sandbox.folder("fake-cdp"))
    env = {
      "FAKE_CDP_DIR" => fake,
      "FAKE_CDP_QUEUE" => File.join(fake, "queue"),
      "FAKE_CDP_URL" => url,
      "NODE_OPTIONS" => "--import=file://#{FAKE_CDP}",
    }
    log_file = File.join(fake, "bridge.log")
    pid = spawn(env, "node", BRIDGE, "ws://127.0.0.1:1/devtools/browser/fake", folder, Talk::Markdown::MODULES, out: log_file, err: log_file)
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

  def context_event(id: 7, frame: "F1")
    { "method" => "Runtime.executionContextCreated", "sessionId" => "S1",
      "params" => { "context" => { "id" => id, "name" => "talk-comments", "auxData" => { "frameId" => frame, "isDefault" => false } } } }
  end

  def binding_event(message:, id: 7)
    { "method" => "Runtime.bindingCalled", "sessionId" => "S1",
      "params" => { "name" => "talkSend", "executionContextId" => id, "payload" => JSON.generate(message) } }
  end

  def navigated_event(url, frame: "F1")
    { "method" => "Page.frameNavigated", "sessionId" => "S1", "params" => { "frame" => { "id" => frame, "url" => url } } }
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

  def page_html(body = "本文の段落です。", questions: [])
    Talk::Page.new(title: "題", body: body, questions: questions).render.html
  end

  def with_probe(html, scenario, script:)
    libraries = if script
      <<~SCRIPTS
        <script>
        window.__sent = [];
        window.talkSend = (message) => { window.__sent.push(JSON.parse(message)); };
        #{File.read(PAGE_SCRIPT)}
        </script>
      SCRIPTS
    else
      ""
    end
    probe = <<~HTML
      #{libraries}
      <script>
      (() => {
        const report = (value) => {
          const encoded = encodeURIComponent(JSON.stringify(value));
          document.documentElement.dataset.result = encoded;
          if (window.parent !== window) window.parent.postMessage(encoded, "*");
        };
        const pageText = () => {
          const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, {
            acceptNode(node) {
              return node.parentElement?.closest(".tk-card,.tk-bar,.tk-float,script,style") ? NodeFilter.FILTER_REJECT : NodeFilter.FILTER_ACCEPT;
            },
          });
          let text = "";
          while (walker.nextNode()) text += walker.currentNode.data;
          return text;
        };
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

  def probe(html, scenario, script: true, frame_width: nil)
    @probe_count = (@probe_count || 0) + 1
    inner = sandbox.write("probe-#{@probe_count}.html", with_probe(html, scenario, script:))
    file = inner
    if frame_width
      file = sandbox.write("frame-#{@probe_count}.html", <<~HTML)
        <!doctype html><meta charset="utf-8"><style>html,body{margin:0;background:#110b07}iframe{width:#{frame_width}px;height:700px;border:0;display:block}</style>
        <iframe src="#{File.basename(inner)}"></iframe>
        <script>addEventListener("message", (event) => { document.documentElement.dataset.result = String(event.data); });</script>
      HTML
    end
    dom = sandbox.run([CHROME, "--headless=new", "--user-data-dir=#{sandbox.folder('profile')}", "--no-first-run",
                       "--use-mock-keychain", "--virtual-time-budget=2000", "--dump-dom", "file://#{file}"]).stdout
    raw = dom[/data-result="([^"]*)"/, 1]
    raise "probe result missing: #{dom[-1500..]}" unless raw
    result = JSON.parse(URI.decode_www_form_component(CGI.unescapeHTML(raw)))
    raise "probe error: #{result['__probeError']}" if result.is_a?(Hash) && result["__probeError"]
    result
  end

  requirement "talk は、「Comment」を押すと、選んだ文に色を付け、段落や表や箇条書きやコードのすぐ下にカードを出す" do
    it "4種類の要素のどれでも、すぐ下に書く欄のあるカードを出し、文に色を付ける" do
      body = "本文の段落です。\n\n- 箇条書きの項目です。\n\n| 列1 | 列2 |\n|---|---|\n| セル | 値 |\n\n```ruby\ndef a = 1\n```\n"
      result = probe(page_html(body), <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        const placed = {};
        for (const selector of ["p", "ul", "table", "pre"]) {
          try {
            document.activeElement?.blur();
            const block = document.querySelector(selector);
            const walker = document.createTreeWalker(block, NodeFilter.SHOW_TEXT);
            let node = walker.nextNode();
            while (node && !node.data.trim()) node = walker.nextNode();
            const from = node.data.length - node.data.trimStart().length;
            const range = document.createRange();
            range.setStart(node, from);
            range.setEnd(node, from + Math.min(3, node.data.trim().length));
            const selection = getSelection();
            selection.removeAllRanges();
            selection.addRange(range);
            block.dispatchEvent(new MouseEvent("mouseup", { bubbles: true }));
            click("Comment");
            const card = block.nextElementSibling;
            placed[selector] = { card: card?.classList.contains("tk-card") ?? false, field: Boolean(card?.querySelector(".tk-field")) };
            getSelection().removeAllRanges();
          } catch (error) {
            placed[selector] = { failed: `${error.stack} bar=${Boolean(document.querySelector(".tk-bar"))} text=${getSelection().toString()}` };
          }
        }
        report({ placed, highlights: CSS.highlights.get("talkComment")?.size ?? 0 });
      JS
      expect(result["placed"].values).to all(eq("card" => true, "field" => true))
      expect(result["highlights"]).to eq 4
    end
  end

  requirement "talk は、欄の文が変わるたびに、書いた所までの文を、報告の .comments.json に書く" do
    it "欄に1字打つたびに、書いた文を save で送る" do
      result = probe(page_html, <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        click("Comment");
        const field = document.querySelector(".tk-field");
        type(field, "あ");
        type(field, "あい");
        const saves = window.__sent.filter((message) => message.type === "save");
        const last = saves.at(-1).comments[0];
        report({ texts: saves.map((message) => message.comments[0].text), quote: last.quote,
                 start: last.start, end: last.end, text: pageText().slice(last.start, last.end) });
      JS
      expect(result["texts"]).to eq %w[あ あい]
      expect(result.values_at("quote", "text")).to eq ["本文の", "本文の"]
      expect(result["end"] - result["start"]).to eq 3
      expect(result["start"]).to be >= 0
    end

    it "届いた save を本文の上からの順に並べ、同じフォルダの . で始まる一時ファイルで書く" do
      folder = sandbox.folder("report")
      url = report_files(folder, "20261229-103117")
      fake = start_bridge(folder, url)
      emit_events(fake, context_event, binding_event(message: {
        type: "save",
        revision: 4,
        comments: [
          { "id" => "kb", "quote" => "後", "start" => 20, "end" => 21, "text" => "二つ目" },
          { "id" => "ka", "quote" => "前", "start" => 5, "end" => 6, "text" => "一つ目" },
        ],
      }))
      file = comments_file(folder, "20261229-103117")
      wait_for { File.exist?(file) && JSON.parse(File.read(file)).size == 2 }
      expect(JSON.parse(File.read(file))).to eq [
        { "id" => "ka", "quote" => "前", "start" => 5, "end" => 6, "text" => "一つ目" },
        { "id" => "kb", "quote" => "後", "start" => 20, "end" => 21, "text" => "二つ目" },
      ]
      expect(Dir.children(folder).grep(/\A\./)).to eq []
      expect(wait_for_evaluate(fake).last.first).to eq("type" => "saved", "revision" => 4)
    end
  end

  requirement "talk は、カードの「Delete」を押すと、カードと文の色を消し、.comments.json からも外す" do
    it "カードと色を消し、消した後のコメントで save を送る" do
      result = probe(page_html, <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        click("Comment");
        type(document.querySelector(".tk-field"), "消す文");
        click("Save");
        click("Delete");
        report({ cards: document.querySelectorAll(".tk-card").length,
                 highlights: CSS.highlights.get("talkComment")?.size ?? 0,
                 saved: window.__sent.filter((message) => message.type === "save").at(-1)?.comments ?? null });
      JS
      expect(result["cards"]).to eq 0
      expect(result["highlights"]).to eq 0
      expect(result["saved"]).to eq []
    end
  end

  requirement "talk は、前にコメントを付けた報告を開くと、送っていないコメントを、付けた所に、書いた所までの文ごと出す" do
    it "保存した位置のすぐ下に、書いた文のカードと色を出す" do
      result = probe(page_html, <<~JS)
        const paragraph = find("p", "本文の段落");
        const text = pageText();
        const start = text.indexOf("本文の");
        const quote = "本文の";
        window.talkReceive({ type: "comments", comments: [{ id: "k1", quote, start, end: start + quote.length, text: "戻した文" }] });
        const card = document.querySelector(".tk-card");
        report({ placed: paragraph.nextElementSibling === card, text: card?.querySelector(".tk-text")?.textContent ?? null,
                 highlights: CSS.highlights.get("talkComment")?.size ?? 0 });
      JS
      expect(result).to eq("placed" => true, "text" => "戻した文", "highlights" => 1)
    end

    it "開いた時に、返事に送ったと書かれたコメントを除いてページへ渡す" do
      folder = sandbox.folder("report")
      url = report_files(folder, "20261229-103117")
      File.write(comments_file(folder, "20261229-103117"), JSON.generate([
        { "id" => "k1", "quote" => "送った", "start" => 0, "end" => 3, "text" => "済み" },
        { "id" => "k2", "quote" => "残す", "start" => 5, "end" => 7, "text" => "書きかけ" },
      ]))
      File.write(replies_file(folder, "20261229-103117"), JSON.generate([
        { "text" => "返事", "at" => "2026-12-29T11:01:00+09:00", "comments" => [{ "id" => "k1", "text" => "済み" }] },
      ]))
      fake = start_bridge(folder, url)
      emit_events(fake, context_event, binding_event(message: { type: "load" }))
      message, context_id = wait_for_evaluate(fake).first
      expect(context_id).to eq 7
      expect(message["type"]).to eq "comments"
      expect(message["comments"].map { it["id"] }).to eq ["k2"]
      wait_for(2) { JSON.parse(File.read(comments_file(folder, "20261229-103117"))).map { it["id"] } == ["k2"] }
    end
  end

  requirement "talk は、返事に id と text の両方が同じコメントが書かれると、2秒以内に、カードを消し、.comments.json から外す" do
    it "2秒以内に、返事と同じ id と text のコメントだけをファイルから外し、ページに消すよう伝える" do
      folder = sandbox.folder("report")
      url = report_files(folder, "20261229-103117")
      File.write(comments_file(folder, "20261229-103117"), JSON.generate([
        { "id" => "k1", "quote" => "前", "start" => 0, "end" => 1, "text" => "送った文" },
        { "id" => "k1", "quote" => "前", "start" => 0, "end" => 1, "text" => "書き足した文" },
      ]))
      fake = start_bridge(folder, url)
      emit_events(fake, context_event, binding_event(message: { type: "load" }))
      wait_for_evaluate(fake)
      File.write(replies_file(folder, "20261229-103117"), JSON.generate([
        { "text" => "返事", "at" => "2026-12-29T11:01:00+09:00", "comments" => [{ "id" => "k1", "text" => "送った文" }] },
      ]))
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      wait_for(2) { evaluate_messages(fake).any? { it.first["type"] == "remove" } }
      elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
      expect(elapsed).to be < 2
      remaining = JSON.parse(File.read(comments_file(folder, "20261229-103117")))
      expect(remaining.map { it["text"] }).to eq ["書き足した文"]
      expect(evaluate_messages(fake).find { it.first["type"] == "remove" }.first)
        .to eq("type" => "remove", "comments" => [{ "id" => "k1", "text" => "送った文" }])
    end
  end

  requirement "talk は、コメントをファイルに書けない場合、カードに「保存できませんでした」と出し、書いた文を欄に残す" do
    it "書けない時に保存できませんでしたと伝え、欄の文を残す" do
      result = probe(page_html, <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        click("Comment");
        type(document.querySelector(".tk-field"), "残す文");
        const revision = window.__sent.filter((message) => message.type === "save").at(-1).revision;
        window.talkReceive({ type: "save_failed", revision });
        const card = document.querySelector(".tk-card");
        const error = card.querySelector(".tk-error")?.textContent ?? null;
        const kept = card.querySelector(".tk-field")?.innerText ?? null;
        report({ error, kept });
      JS
      expect(result).to eq("error" => "保存できませんでした", "kept" => "残す文")
    end
  end

  requirement "talk は、開いているページの報告が消された場合、書いたコメントを保存せず、ページに保存の失敗を返す" do
    it "消された後の save に save_failed を返し、コメントのファイルを作らない" do
      folder = sandbox.folder("report")
      fake = start_bridge(folder, report_files(folder, "first"))
      emit_events(fake, context_event, binding_event(message: { type: "load" }))
      wait_for_evaluate(fake)
      FileUtils.rm([File.join(folder, "first.json"), File.join(folder, "first.html")])
      comment = { id: "k1", quote: "first", start: 0, end: 5, text: "消えた後" }
      emit_events(fake, binding_event(message: { type: "save", revision: 3, comments: [comment] }))
      wait_for { evaluate_messages(fake).any? { it.first["type"] == "save_failed" } }
      expect(evaluate_messages(fake)).to include([{ "type" => "save_failed", "revision" => 3 }, 7])
      expect(File.exist?(comments_file(folder, "first"))).to be false
    end
  end

  requirement "talk は、欄の中で Escape を押しても、窓を閉じず、書いた文を消さない" do
    it "欄の中で Escape を押しても、窓は閉じず、欄の文が残る" do
      result = probe(page_html, <<~JS)
        window.close = () => { window.__closed = true; };
        window.talkReceive({ type: "comments", comments: [] });
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        click("Comment");
        const field = document.querySelector(".tk-field");
        type(field, "残す文");
        field.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", bubbles: true, cancelable: true }));
        report({ closed: Boolean(window.__closed), text: field.innerText, card: Boolean(field.closest(".tk-card")) });
      JS
      expect(result).to eq("closed" => false, "text" => "残す文", "card" => true)
    end
  end

  requirement "talk は、外のサイトへ移った後にページから何が届いても、捨てて、ファイルを書かず、プログラムを動かさない" do
    it "外へ移った後に同じ文脈と新しい文脈から届いた物を捨て、戻った時だけ受ける" do
      folder = sandbox.folder("report")
      allowed = report_files(folder, "first")
      fake = start_bridge(folder, allowed)
      evil = { "type" => "save", "comments" => [{ "id" => "evil", "quote" => "前", "start" => 0, "end" => 1, "text" => "持ち出し" }] }
      emit_events(fake, context_event,
                  binding_event(message: { type: "load" }),
                  navigated_event("https://example.com/"),
                  binding_event(message: evil.merge("url" => allowed)),
                  binding_event(message: { type: "load" }, id: 7),
                  context_event(id: 8),
                  binding_event(message: evil, id: 8))
      wait_for_evaluate(fake)
      sleep 0.3
      emit_events(fake, navigated_event(allowed), context_event(id: 9), binding_event(message: { type: "load" }, id: 9))
      messages = wait_for_evaluate(fake, 2)
      expect(messages.size).to eq 2
      expect(messages.map { it.first["type"] }).to eq %w[comments comments]
      expect(File.exist?(comments_file(folder, "first"))).to be false
    end
  end
end
