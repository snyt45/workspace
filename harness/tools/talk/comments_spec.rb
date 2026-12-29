require "cgi/escape"
require "json"
require "timeout"
require "uri"
require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"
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
    pid = spawn(env, "node", BRIDGE, "ws://127.0.0.1:1/devtools/browser/fake", folder, out: log_file, err: log_file)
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

  def choice_question(text)
    { "text" => text, "why" => "推す理由: 理由", "answers" => ["案A", "案B"], "due" => nil, "meanwhile" => nil, "from" => nil,
      "recommended" => "案A", "example" => "例: 今はA", "outcomes" => ["結果A", "結果B"], "decided" => "無し", "evidence" => nil }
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
        const report = (value) => { document.documentElement.dataset.result = encodeURIComponent(JSON.stringify(value)); };
        const pageText = () => {
          const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, {
            acceptNode(node) {
              return node.parentElement?.closest(".tk-card,.tk-bar,.tk-foot,script,style") ? NodeFilter.FILTER_REJECT : NodeFilter.FILTER_ACCEPT;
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

  def probe(html, scenario, script: true)
    file = sandbox.write("probe-#{@probe_count = (@probe_count || 0) + 1}.html", with_probe(html, scenario, script:))
    dom = sandbox.run([CHROME, "--headless=new", "--user-data-dir=#{sandbox.folder('profile')}", "--no-first-run",
                       "--use-mock-keychain", "--virtual-time-budget=2000", "--dump-dom", "file://#{file}"]).stdout
    raw = dom[/data-result="([^"]*)"/, 1]
    raise "probe result missing: #{dom[-1500..]}" unless raw
    result = JSON.parse(URI.decode_www_form_component(CGI.unescapeHTML(raw)))
    raise "probe error: #{result['__probeError']}" if result.is_a?(Hash) && result["__probeError"]
    result
  end

  def open_card(body = "本文の段落です。")
    probe(page_html(body), <<~JS)
      window.talkReceive({ type: "comments", comments: [] });
      const paragraph = find("p", "本文の段落");
      selectText(paragraph, 0, 3);
      click("コメント");
    JS
  end

  requirement "talk は、ページの文をマウスでなぞると、選んだ所のすぐ下に「コメント」のボタンを出す" do
    it "文を選ぶと下にボタンが出て、選ぶのをやめると消える" do
      result = probe(page_html, <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 1, 5);
        const bar = document.querySelector(".tk-bar");
        const button = bar?.querySelector(".tk-button");
        const textRect = getSelection().getRangeAt(0).getBoundingClientRect();
        const barRect = bar?.getBoundingClientRect();
        const gap = barRect ? barRect.top - textRect.bottom : null;
        getSelection().removeAllRanges();
        document.body.dispatchEvent(new MouseEvent("mouseup", { bubbles: true }));
        report({ label: button?.textContent ?? null, gap, after: document.querySelector(".tk-bar") !== null });
      JS
      expect(result["label"]).to eq "コメント"
      expect(result["gap"]).to be_between(0, 8)
      expect(result["after"]).to be false
    end
  end

  requirement "talk は、コメントを押すと、選んだ文に色を付け、段落や表や箇条書きやコードのすぐ下にカードを出す" do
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
            click("コメント");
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

    it "質問の表の dl の文を選ぶと、カードは dl の外のすぐ下に出る" do
      result = probe(page_html("本文です。", questions: [choice_question("質問")]), <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        const dt = find("dt", "推す理由");
        selectText(dt, 0, 3);
        click("コメント");
        const dl = dt.closest("dl");
        report({ afterDl: dl.nextElementSibling?.classList.contains("tk-card") ?? false,
                 insideDl: Boolean(dl.querySelector(".tk-card")) });
      JS
      expect(result).to eq("afterDl" => true, "insideDl" => false)
    end
  end

  requirement "talk は、欄の文が変わるたびに、書いた所までの文を、報告の .comments.json に書く" do
    it "欄に1字打つたびに、書いた文を save で送る" do
      result = probe(page_html, <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        click("コメント");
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

    it "カードをまたいで選んでも、quote はカードの文を除いた本文の文で、start と end の切り出しに合う" do
      result = probe(page_html("前の段落です。\n\n後の段落です。"), <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        const first = find("p", "前の段落");
        const second = find("p", "後の段落");
        selectText(first, 1, 4);
        click("コメント");
        type(document.querySelector(".tk-field"), "中");
        click("決める");
        const firstNode = document.createTreeWalker(first, NodeFilter.SHOW_TEXT).nextNode();
        const secondNode = document.createTreeWalker(second, NodeFilter.SHOW_TEXT).nextNode();
        const range = document.createRange();
        range.setStart(firstNode, 0);
        range.setEnd(secondNode, 2);
        const selection = getSelection();
        selection.removeAllRanges();
        selection.addRange(range);
        second.dispatchEvent(new MouseEvent("mouseup", { bubbles: true }));
        click("コメント");
        type(document.querySelector(".tk-field"), "後");
        const last = window.__sent.filter((message) => message.type === "save").at(-1).comments.at(-1);
        report({ quote: last.quote, sliced: pageText().slice(last.start, last.end),
                 hasCardText: last.quote.includes("中"), hasBoth: last.quote.includes("前の段落") && last.quote.includes("後の") });
      JS
      expect(result["quote"]).to eq result["sliced"]
      expect(result["hasCardText"]).to be false
      expect(result["hasBoth"]).to be true
    end
  end

  requirement "talk は、カードの「決める」を押すと、欄を閉じ、書いた文と「直す」「消す」のボタンを出す" do
    it "書いた文を文字で出し、欄をなくす" do
      result = probe(page_html, <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        click("コメント");
        type(document.querySelector(".tk-field"), "直す文");
        click("決める");
        const card = document.querySelector(".tk-card");
        report({ field: card.querySelector(".tk-field") !== null, text: card.querySelector(".tk-text")?.textContent ?? null,
                 buttons: buttonsIn(card).map((node) => node.textContent) });
      JS
      expect(result).to eq("field" => false, "text" => "直す文", "buttons" => %w[直す 消す])
    end
  end

  requirement "talk は、欄が空のまま「決める」を押すと、カードを消す" do
    it "書く欄もカードも残さない" do
      result = probe(page_html, <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        click("コメント");
        click("決める");
        report({ cards: document.querySelectorAll(".tk-card").length,
                 highlights: CSS.highlights.get("talkComment")?.size ?? 0,
                 saved: window.__sent.filter((message) => message.type === "save").at(-1)?.comments ?? null });
      JS
      expect(result["cards"]).to eq 0
      expect(result["highlights"]).to eq 0
      expect(result["saved"]).to eq []
    end
  end

  requirement "talk は、カードの「直す」を押すと、書いた文の入った欄を出す" do
    it "直前の文を入れた欄を出し、書き足した文で決め直せる" do
      result = probe(page_html, <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        click("コメント");
        type(document.querySelector(".tk-field"), "直す前");
        click("決める");
        click("直す");
        const field = document.querySelector(".tk-field");
        const shown = field?.innerText ?? null;
        type(field, "直した後");
        click("決める");
        report({ shown, text: document.querySelector(".tk-text")?.textContent ?? null });
      JS
      expect(result).to eq("shown" => "直す前", "text" => "直した後")
    end
  end

  requirement "talk は、カードの「消す」を押すと、カードと文の色を消し、.comments.json からも外す" do
    it "カードと色を消し、消した後のコメントで save を送る" do
      result = probe(page_html, <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        click("コメント");
        type(document.querySelector(".tk-field"), "消す文");
        click("決める");
        click("消す");
        report({ cards: document.querySelectorAll(".tk-card").length,
                 highlights: CSS.highlights.get("talkComment")?.size ?? 0,
                 saved: window.__sent.filter((message) => message.type === "save").at(-1)?.comments ?? null });
      JS
      expect(result["cards"]).to eq 0
      expect(result["highlights"]).to eq 0
      expect(result["saved"]).to eq []
    end
  end

  requirement "talk は、コメントが1件以上ある間、ページの下の端に、件数と「一覧」のボタンを出す" do
    it "コメントが無い間は隠し、書いたら件数と一覧のボタンを出す" do
      result = probe(page_html, <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        const before = document.querySelector(".tk-foot")?.hidden ?? null;
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        click("コメント");
        const opened = document.querySelector(".tk-foot")?.hidden ?? null;
        const field = document.querySelector(".tk-field");
        type(field, "  ");
        const blank = document.querySelector(".tk-foot")?.hidden ?? null;
        type(field, "書いた");
        const footer = document.querySelector(".tk-foot");
        report({ before, opened, blank, hidden: footer.hidden, text: footer.textContent,
                 buttons: buttonsIn(footer).map((node) => node.textContent) });
      JS
      expect(result["before"]).to be true
      expect(result["opened"]).to be true
      expect(result["blank"]).to be true
      expect(result["hidden"]).to be false
      expect(result["text"]).to include("1件")
      expect(result["buttons"]).to eq ["一覧"]
    end
  end

  requirement "talk は、「一覧」を押すと、コメントごとに、選んだ文の頭と、書いた文と、移るボタンと「消す」のボタンを出す" do
    it "選んだ文の頭と文と2つのボタンを出し、消すとカードを消し、移るでカードを画面に入れる" do
      result = probe(page_html, <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        Element.prototype.scrollIntoView = function () { window.__movedTo = this; };
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        click("コメント");
        type(document.querySelector(".tk-field"), "あい");
        click("決める");
        click("一覧");
        const item = document.querySelector(".tk-foot-item");
        const shown = { text: item?.textContent ?? null, buttons: buttonsIn(item).map((node) => node.textContent) };
        click("そこへ移る", item);
        const moved = window.__movedTo?.classList.contains("tk-card") ?? false;
        click("消す", item);
        report({ shown, moved, cards: document.querySelectorAll(".tk-card").length });
      JS
      expect(result["shown"]["text"]).to include("「本文の」", "あい")
      expect(result["shown"]["buttons"]).to eq %w[そこへ移る 消す]
      expect(result["moved"]).to be true
      expect(result["cards"]).to eq 0
    end
  end

  requirement "talk は、前にコメントを付けた報告を開くと、送っていないコメントを、付けた所に、書いた文ごと出す" do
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

    it "コメントのファイルが無い時と読めない時は、0件として渡す" do
      folder = sandbox.folder("report")
      url = report_files(folder, "20261229-103117")
      fake = start_bridge(folder, url)
      emit_events(fake, context_event, binding_event(message: { type: "load" }))
      expect(wait_for_evaluate(fake).first.first).to eq("type" => "comments", "comments" => [])
      File.write(comments_file(folder, "20261229-103117"), "{")
      emit_events(fake, binding_event(message: { type: "load" }))
      wait_for_evaluate(fake, 2)
      expect(evaluate_messages(fake).last.first).to eq("type" => "comments", "comments" => [])
    end
  end

  requirement "talk は、付けた所の文が見つからない場合、カードを、ページの終わりに、選んだ文と一緒に出す" do
    it "文が変わって見つからないコメントは、選んだ文を見せてページの終わりに出す" do
      result = probe(page_html, <<~JS)
        window.talkReceive({ type: "comments", comments: [{ id: "k1", quote: "消えた文", start: 9999, end: 9994, text: "書いた" }] });
        const cards = document.querySelectorAll(".tk-card");
        const card = cards[0];
        const body = [...document.body.children];
        report({ cards: cards.length, quote: card.querySelector(".tk-quote")?.textContent ?? null,
                 text: card.querySelector(".tk-text")?.textContent ?? null,
                 beforeFooter: card.nextElementSibling?.classList.contains("tk-foot") ?? false,
                 atEnd: body.indexOf(card) >= body.length - 2 });
      JS
      expect(result).to eq("cards" => 1, "quote" => "消えた文", "text" => "書いた", "beforeFooter" => true, "atEnd" => true)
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

    it "ページは、id と text が同じコメントのカードと色を消し、text が違うコメントは残して保存し直す" do
      result = probe(page_html, <<~JS)
        const paragraph = find("p", "本文の段落");
        const text = pageText();
        const start = text.indexOf("本文の");
        window.talkReceive({ type: "comments", comments: [
          { id: "k1", quote: "本文の", start, end: start + 3, text: "書いた" },
          { id: "k2", quote: "段落", start: start + 4, end: start + 6, text: "書き足し" },
        ] });
        window.talkReceive({ type: "remove", comments: [{ id: "k1", text: "書いた" }, { id: "k2", text: "送った時" }] });
        report({ cards: document.querySelectorAll(".tk-card").length,
                 quotes: [...document.querySelectorAll(".tk-quote")].length,
                 text: document.querySelector(".tk-card")?.querySelector(".tk-text")?.textContent ?? null,
                 saved: window.__sent.filter((message) => message.type === "save").at(-1)?.comments.map((comment) => [comment.id, comment.text]) ?? null });
      JS
      expect(result["cards"]).to eq 1
      expect(result["text"]).to eq "書き足し"
      expect(result["saved"]).to eq [["k2", "書き足し"]]
    end
  end

  requirement "talk は、コメントをファイルに書けない場合、カードに「保存できませんでした」と出し、書いた文を欄に残す" do
    it "書けない時に保存できませんでしたと伝え、欄の文を残す" do
      result = probe(page_html, <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        click("コメント");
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

    it "書けない時は、ページに save_failed を送る" do
      folder = sandbox.folder("report")
      url = report_files(folder, "20261229-103117")
      FileUtils.mkdir_p(comments_file(folder, "20261229-103117"))
      fake = start_bridge(folder, url)
      emit_events(fake, context_event, binding_event(message: {
        type: "save", revision: 5, comments: [{ "id" => "k1", "quote" => "前", "start" => 0, "end" => 1, "text" => "書いた" }],
      }))
      message, = wait_for_evaluate(fake).last
      expect(message).to eq("type" => "save_failed", "revision" => 5)
    end

    it "「決める」の保存に失敗すると、欄に文を残して保存できませんでしたと出す" do
      result = probe(page_html, <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        click("コメント");
        type(document.querySelector(".tk-field"), "残す文");
        click("決める");
        const revision = window.__sent.filter((message) => message.type === "save").at(-1).revision;
        window.talkReceive({ type: "save_failed", revision });
        const card = document.querySelector(".tk-card");
        report({ field: card.querySelector(".tk-field")?.innerText ?? null,
                 error: card.querySelector(".tk-error")?.textContent ?? null });
      JS
      expect(result).to eq("field" => "残す文", "error" => "保存できませんでした")
    end

    it "「消す」の保存に失敗すると、カードを戻し、欄に文を残して保存できませんでしたと出す" do
      result = probe(page_html, <<~JS)
        const paragraph = find("p", "本文の段落");
        const text = pageText();
        const start = text.indexOf("本文の");
        window.talkReceive({ type: "comments", comments: [{ id: "k1", quote: "本文の", start, end: start + 3, text: "残す文" }] });
        click("消す");
        const revision = window.__sent.filter((message) => message.type === "save").at(-1).revision;
        window.talkReceive({ type: "save_failed", revision });
        const card = document.querySelector(".tk-card");
        report({ cards: document.querySelectorAll(".tk-card").length,
                 afterParagraph: paragraph.nextElementSibling === card,
                 field: card?.querySelector(".tk-field")?.innerText ?? null,
                 error: card?.querySelector(".tk-error")?.textContent ?? null,
                 highlights: CSS.highlights.get("talkComment")?.size ?? 0 });
      JS
      expect(result).to eq("cards" => 1, "afterParagraph" => true, "field" => "残す文",
                           "error" => "保存できませんでした", "highlights" => 1)
    end
  end

  requirement "talk は、欄の中で Escape を押しても、窓を閉じず、書いた文を消さない" do
    it "欄の中で Escape を押しても、窓は閉じず、欄の文が残る" do
      result = probe(page_html, <<~JS)
        window.close = () => { window.__closed = true; };
        window.talkReceive({ type: "comments", comments: [] });
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        click("コメント");
        const field = document.querySelector(".tk-field");
        type(field, "残す文");
        field.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", bubbles: true, cancelable: true }));
        report({ closed: Boolean(window.__closed), text: field.innerText, card: Boolean(field.closest(".tk-card")) });
      JS
      expect(result).to eq("closed" => false, "text" => "残す文", "card" => true)
    end

    it "前に書かれた報告のページの Escape でも、欄の中では窓を閉じない" do
      preload = "<script>window.__sent=[];window.talkSend=(m)=>window.__sent.push(JSON.parse(m));#{File.read(PAGE_SCRIPT)}</script>"
      old_html = page_html.sub(/<script>addEventListener\("keydown".*?<\/script>/,
                               "#{preload}<script>addEventListener(\"keydown\",(e)=>{if(e.key===\"Escape\")window.close()},true)</script>")
      result = probe(old_html, <<~JS, script: false)
        window.close = () => { window.__closed = true; };
        window.talkReceive({ type: "comments", comments: [] });
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        click("コメント");
        const field = document.querySelector(".tk-field");
        type(field, "残す文");
        field.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", bubbles: true, cancelable: true }));
        report({ closed: Boolean(window.__closed), text: field.innerText });
      JS
      expect(result).to eq("closed" => false, "text" => "残す文")
    end
  end

  requirement "talk は、欄の外で Escape を押すと、今と同じに窓を閉じる" do
    it "欄の外で Escape を押すと、window.close を呼ぶ" do
      result = probe(page_html, <<~JS)
        window.close = () => { window.__closed = true; };
        window.talkReceive({ type: "comments", comments: [] });
        document.body.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", bubbles: true, cancelable: true }));
        report({ closed: Boolean(window.__closed) });
      JS
      expect(result).to eq("closed" => true)
    end
  end

  requirement "talk は、報告のページに、「送る」のボタンも、キーボードのショートカットも足さない" do
    it "送るのボタンが無く、キーを押してもコメントが開かず、Cmd+Enter でも決まらない" do
      result = probe(page_html, <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        click("コメント");
        const field = document.querySelector(".tk-field");
        type(field, "文");
        field.dispatchEvent(new KeyboardEvent("keydown", { key: "Enter", metaKey: true, bubbles: true, cancelable: true }));
        const stillField = Boolean(document.querySelector(".tk-field"));
        getSelection().removeAllRanges();
        paragraph.dispatchEvent(new KeyboardEvent("keydown", { key: ",", bubbles: true }));
        paragraph.dispatchEvent(new KeyboardEvent("keydown", { key: "m", bubbles: true }));
        const cardCount = document.querySelectorAll(".tk-card").length;
        const labels = buttonsIn().map((node) => node.textContent);
        report({ stillField, cardCount, labels });
      JS
      expect(result["stillField"]).to be true
      expect(result["cardCount"]).to eq 1
      expect(result["labels"]).not_to include("送る")
      expect(result["labels"].join).not_to include("送る")
    end
  end

  requirement "talk は、報告の窓の外で開いた報告のページに、コメントのボタンを出さない" do
    it "コメントの仕組みを入れないページでは、文を選んでもボタンもカードも出ない" do
      html = page_html
      expect(html).not_to include("talkSend", "tk-card", "tk-bar")
      result = probe(html, <<~JS, script: false)
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        report({ bar: document.querySelector(".tk-bar") !== null, cards: document.querySelectorAll(".tk-card").length });
      JS
      expect(result).to eq("bar" => false, "cards" => 0)
    end
  end

  requirement "talk は、質問の表が隠れている間、付けたコメントのカードも隠し、一覧には別の質問の表にありますと出す" do
    it "表を隠すとカードも隠れ、一覧の行は移るボタンの代わりに文を出す" do
      result = probe(page_html("本文です。", questions: [choice_question("一つ目"), choice_question("二つ目")]), <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        const section = document.querySelector('.talk-choice[data-question="2"]');
        const paragraph = [...section.querySelectorAll("p")].find((node) => node.textContent.includes("例:"));
        selectText(paragraph, 0, 2);
        click("コメント");
        type(document.querySelector(".tk-field"), "表へのコメント");
        click("決める");
        click("一覧");
        const shownBefore = { hidden: document.querySelector(".tk-card").hidden,
                              move: buttonsIn(document.querySelector(".tk-foot-item")).map((node) => node.textContent) };
        location.hash = "#talk-question-1";
        dispatchEvent(new HashChangeEvent("hashchange"));
        const item = document.querySelector(".tk-foot-item");
        const shownAfter = { hidden: document.querySelector(".tk-card").hidden,
                             text: item?.textContent ?? null,
                             move: buttonsIn(item).map((node) => node.textContent) };
        report({ before: shownBefore, after: shownAfter });
      JS
      expect(result["before"]).to eq("hidden" => false, "move" => %w[そこへ移る 消す])
      expect(result["after"]["hidden"]).to be true
      expect(result["after"]["text"]).to include("別の質問の表にあります")
      expect(result["after"]["move"]).to eq ["消す"]
    end
  end

  requirement "talk は、今のページが、talk show に渡した報告と同じフォルダにある報告のページの間だけ、ページから届いた物を受ける" do
    it "同じフォルダの報告のページだけを受け、ほかのフォルダや報告でないページの物は捨てる" do
      folder = sandbox.folder("report")
      other = sandbox.folder("other")
      allowed = report_files(folder, "first")
      File.write(File.join(folder, "plain.html"), "<p>報告でないページ</p>")
      other_url = report_files(other, "second")
      fake = start_bridge(folder, allowed)
      binding = bridge_log(fake).find { it["method"] == "Runtime.addBinding" }
      script = bridge_log(fake).find { it["method"] == "Page.addScriptToEvaluateOnNewDocument" }
      expect(binding.dig("params", "name")).to eq "talkSend"
      expect(binding.dig("params", "executionContextName")).to eq script.dig("params", "worldName")
      expect(script.dig("params", "source")).to include("talkReceive")
      comment = { "id" => "k1", "quote" => "前", "start" => 0, "end" => 1, "text" => "書いた" }
      emit_events(fake, context_event,
                  binding_event(message: { type: "save", revision: 1, comments: [comment] }),
                  navigated_event(other_url),
                  binding_event(message: { type: "save", revision: 2, comments: [comment.merge("id" => "k2")] }),
                  navigated_event("file://#{File.join(folder, 'plain.html')}"),
                  binding_event(message: { type: "save", revision: 3, comments: [comment.merge("id" => "k3")] }),
                  navigated_event("https://example.com/"),
                  binding_event(message: { type: "save", revision: 4, comments: [comment.merge("id" => "k4")] }))
      wait_for { File.exist?(comments_file(folder, "first")) }
      sleep 0.3
      expect(JSON.parse(File.read(comments_file(folder, "first"))).map { it["id"] }).to eq ["k1"]
      expect(File.exist?(comments_file(folder, "plain"))).to be false
      expect(File.exist?(comments_file(other, "second"))).to be false
    end
  end

  requirement "talk は、今のページがどこかを、ページから届いた中身でなく、CDP で伝える URL で決める" do
    it "ページが送った url が別の報告を指しても、CDP の URL の報告の .comments.json に書く" do
      folder = sandbox.folder("report")
      allowed = report_files(folder, "first")
      other = report_files(folder, "second")
      fake = start_bridge(folder, allowed)
      comment = { "id" => "k1", "quote" => "前", "start" => 0, "end" => 1, "text" => "書いた" }
      emit_events(fake, context_event,
                  binding_event(message: { type: "save", revision: 7, url: other, comments: [comment] }),
                  binding_event(message: { type: "load", url: "https://example.com/" }))
      wait_for { File.exist?(comments_file(folder, "first")) }
      messages = wait_for_evaluate(fake, 2)
      expect(JSON.parse(File.read(comments_file(folder, "first"))).map { it["id"] }).to eq ["k1"]
      expect(File.exist?(comments_file(folder, "second"))).to be false
      expect(messages.map(&:first)).to eq [
        { "type" => "saved", "revision" => 7 },
        { "type" => "comments", "comments" => [comment.merge("id" => "k1")] },
      ]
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

  requirement "talk は、外のサイトへ移ると、コメントのボタンもカードも出さない" do
    it "外のページからは、読み込みも保存も受けない" do
      folder = sandbox.folder("report")
      report_files(folder, "first")
      fake = start_bridge(folder, "https://example.com/page.html")
      emit_events(fake, context_event,
                  binding_event(message: { type: "load" }),
                  binding_event(message: { type: "save", revision: 1, comments: [{ "id" => "k1", "quote" => "前", "start" => 0, "end" => 1, "text" => "書いた" }] }))
      sleep 0.4
      expect(evaluate_messages(fake)).to eq []
      expect(Dir.children(folder).grep(/comments/)).to eq []
    end

    it "外のページでも動く入れ物は、合図を受けるまでボタンもカードも出さない" do
      result = probe(page_html, <<~JS)
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        report({ bar: document.querySelector(".tk-bar") !== null, cards: document.querySelectorAll(".tk-card").length,
                 sent: window.__sent });
      JS
      expect(result).to eq("bar" => false, "cards" => 0, "sent" => [{ "type" => "load" }])
    end
  end
end
