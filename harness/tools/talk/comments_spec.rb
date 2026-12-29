require "cgi/escape"
require "io/console"
require "json"
require "pty"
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

  def start_bridge_pty(folder, url, rows: 24, cols: 80, fake: sandbox.folder("fake-cdp"))
    env = {
      "FAKE_CDP_DIR" => fake,
      "FAKE_CDP_QUEUE" => File.join(fake, "queue"),
      "FAKE_CDP_URL" => url,
      "NODE_OPTIONS" => "--import=file://#{FAKE_CDP}",
      "BRIDGE_LOG" => File.join(fake, "bridge.log"),
    }
    master, writer, pid = PTY.spawn(env, "sh", "-c", 'exec node "$@" >"$BRIDGE_LOG" 2>&1', "sh", BRIDGE,
                                    "ws://127.0.0.1:1/devtools/browser/fake", folder, Talk::Markdown::MODULES)
    master.winsize = [rows, cols]
    (@bridges ||= []) << pid
    (@ptys ||= []) << master << writer
    wait_for { bridge_log(fake).any? { it["method"] == "Page.addScriptToEvaluateOnNewDocument" } }
    { fake:, master: }
  end

  def ready_bridge_pty(folder, url, rows: 24, cols: 80)
    bridge = start_bridge_pty(folder, url, rows:, cols:)
    emit_events(bridge[:fake], context_event, binding_event(message: { type: "load" }))
    wait_for { evaluate_messages(bridge[:fake]).any? { it.first["type"] == "caret_grid" } }
    bridge
  end

  def read_tty(master, seconds: 0.4, until_text: nil)
    buffer = +""
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
    loop do
      if IO.select([master], nil, nil, 0.05)
        begin
          buffer << master.read_nonblock(4096)
        rescue IO::WaitReadable
        rescue EOFError, Errno::EIO
          break
        end
      end
      break if until_text && buffer.include?(until_text)
      break if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
    end
    buffer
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

  requirement "talk は、ページの文をマウスでなぞると、選んだ所のすぐ下に「Comment」のボタンを出す" do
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
      expect(result["label"]).to eq "Comment"
      expect(result["gap"]).to be_between(0, 8)
      expect(result["after"]).to be false
    end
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

    it "質問の表の dl の文を選ぶと、カードは dl の外のすぐ下に出る" do
      result = probe(page_html("本文です。", questions: [choice_question("質問")]), <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        const dt = find("dt", "推す理由");
        selectText(dt, 0, 3);
        click("Comment");
        const dl = dt.closest("dl");
        report({ afterDl: dl.nextElementSibling?.classList.contains("tk-card") ?? false,
                 insideDl: Boolean(dl.querySelector(".tk-card")) });
      JS
      expect(result).to eq("afterDl" => true, "insideDl" => false)
    end
  end

  requirement "talk は、書く欄のあるカードに、「Save」のボタンを出す" do
    it "書く欄のカードに Save のボタンを枠付きで出し、ほかのボタンは出さない" do
      result = probe(page_html, <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        click("Comment");
        const card = document.querySelector(".tk-card");
        const save = card.querySelector(".tk-save");
        const style = save ? getComputedStyle(save) : null;
        report({ labels: buttonsIn(card).map((node) => node.textContent), saveClass: save?.classList.contains("tk-save") ?? false,
                 border: style ? [style.borderStyle, style.borderWidth] : null });
      JS
      expect(result).to eq("labels" => ["Save"], "saveClass" => true, "border" => ["solid", "1px"])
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

    it "カードをまたいで選んでも、quote はカードの文を除いた本文の文で、start と end の切り出しに合う" do
      result = probe(page_html("前の段落です。\n\n後の段落です。"), <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        const first = find("p", "前の段落");
        const second = find("p", "後の段落");
        selectText(first, 1, 4);
        click("Comment");
        type(document.querySelector(".tk-field"), "中");
        click("Save");
        const firstNode = document.createTreeWalker(first, NodeFilter.SHOW_TEXT).nextNode();
        const secondNode = document.createTreeWalker(second, NodeFilter.SHOW_TEXT).nextNode();
        const range = document.createRange();
        range.setStart(firstNode, 0);
        range.setEnd(secondNode, 2);
        const selection = getSelection();
        selection.removeAllRanges();
        selection.addRange(range);
        second.dispatchEvent(new MouseEvent("mouseup", { bubbles: true }));
        click("Comment");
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

  requirement "talk は、書き終えたカードに、書いた文と、文の右に「Edit」「Delete」のボタンを出し、「コメント」の札を出さない" do
    it "書いた文の右に Edit と Delete を出し、欄とコメントの札をなくす" do
      result = probe(page_html, <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        click("Comment");
        type(document.querySelector(".tk-field"), "直す文");
        click("Save");
        const card = document.querySelector(".tk-card");
        const text = card.querySelector(".tk-text");
        const actions = card.querySelector(".tk-actions");
        report({ field: card.querySelector(".tk-field") !== null, text: text?.textContent ?? null,
                 buttons: buttonsIn(actions).map((node) => node.textContent),
                 right: actions.getBoundingClientRect().left >= text.getBoundingClientRect().right - 1,
                 label: card.textContent.includes("コメント"), header: Boolean(card.querySelector("header")) });
      JS
      expect(result).to eq("field" => false, "text" => "直す文", "buttons" => %w[Edit Delete], "right" => true,
                           "label" => false, "header" => false)
    end
  end

  requirement "talk は、欄が空のまま「Save」を押すと、カードを消す" do
    it "書く欄もカードも残さない" do
      result = probe(page_html, <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        click("Comment");
        click("Save");
        report({ cards: document.querySelectorAll(".tk-card").length,
                 highlights: CSS.highlights.get("talkComment")?.size ?? 0,
                 saved: window.__sent.filter((message) => message.type === "save").at(-1)?.comments ?? null });
      JS
      expect(result["cards"]).to eq 0
      expect(result["highlights"]).to eq 0
      expect(result["saved"]).to eq []
    end
  end

  requirement "talk は、カードの「Edit」を押すと、書いた文の入った欄を出す" do
    it "直前の文を入れた欄を出し、書き足した文で決め直せる" do
      result = probe(page_html, <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        click("Comment");
        type(document.querySelector(".tk-field"), "直す前");
        click("Save");
        click("Edit");
        const field = document.querySelector(".tk-field");
        const shown = field?.innerText ?? null;
        type(field, "直した後");
        click("Save");
        report({ shown, text: document.querySelector(".tk-text")?.textContent ?? null });
      JS
      expect(result).to eq("shown" => "直す前", "text" => "直した後")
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

  requirement "talk は、コメントが1件以上ある間、ページの右上に、吹き出しの絵と件数の入ったボタンを、スクロールしても動かない所に出す" do
    it "コメントが無い間は隠し、書いたら右上に絵と件数のボタンを fixed で出し、スクロールしても動かない" do
      body = (["本文の段落です。"] * 40).join("\n\n")
      result = probe(page_html(body), <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        const before = { hidden: document.querySelector(".tk-float").hidden, pill: document.querySelector(".tk-pill") !== null };
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        click("Comment");
        const field = document.querySelector(".tk-field");
        type(field, "  ");
        const blank = document.querySelector(".tk-pill") !== null;
        type(field, "書いた");
        const pill = document.querySelector(".tk-pill");
        const box = document.querySelector(".tk-float");
        const rect = pill.getBoundingClientRect();
        const style = getComputedStyle(box);
        const beforeScroll = rect.top;
        window.scrollTo(0, 400);
        const afterScroll = pill.getBoundingClientRect().top;
        report({
          before, blank,
          icon: Boolean(pill.querySelector("svg path")),
          count: pill.querySelector("b")?.textContent ?? null,
          position: style.position,
          top: Math.round(rect.top),
          right: Math.round(document.documentElement.clientWidth - rect.right),
          stayed: Math.round(afterScroll) === Math.round(beforeScroll),
          scrolled: window.scrollY > 0,
        });
      JS
      expect(result).to eq("before" => { "hidden" => true, "pill" => false }, "blank" => false, "icon" => true, "count" => "1",
                           "position" => "fixed", "top" => 14, "right" => 16, "stayed" => true, "scrolled" => true)
    end
  end

  requirement "talk は、コメントが0件の間、右上のボタンも一覧も出さない" do
    it "開いた直後と、空白だけの文では、ボタンも一覧もない" do
      result = probe(page_html, <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        const before = { pill: document.querySelector(".tk-pill") !== null, panel: document.querySelector(".tk-panel") !== null };
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        click("Comment");
        type(document.querySelector(".tk-field"), "  ");
        report({ before, pill: document.querySelector(".tk-pill") !== null, panel: document.querySelector(".tk-panel") !== null,
                 hidden: document.querySelector(".tk-float").hidden });
      JS
      expect(result).to eq("before" => { "pill" => false, "panel" => false }, "pill" => false, "panel" => false, "hidden" => true)
    end
  end

  requirement "talk は、報告のページの下の端に、件数と一覧の帯を出さない" do
    it "コメントを付けても、下の帯や溜めたコメントの文を出さない" do
      result = probe(page_html, <<~JS)
        const start = pageText().indexOf("本文の");
        window.talkReceive({ type: "comments", comments: [{ id: "k1", quote: "本文の", start, end: start + 3, text: "書いた文" }] });
        report({ foot: document.querySelector(".tk-foot") !== null,
                 band: document.body.innerText.includes("溜めたコメント"),
                 float: document.querySelector(".tk-float")?.hidden ?? null });
      JS
      expect(result).to eq("foot" => false, "band" => false, "float" => false)
    end
  end

  requirement "talk は、右上のボタンを押すと、ボタンのすぐ下に一覧を浮かせて出す" do
    it "ボタンの下に右端をそろえて一覧を出し、幅が狭い時も左にはみ出さない" do
      scenario = <<~JS
        const start = pageText().indexOf("本文の");
        window.talkReceive({ type: "comments", comments: [{ id: "k1", quote: "本文の", start, end: start + 3, text: "書いた文" }] });
        document.querySelector(".tk-pill").click();
        const panel = document.querySelector(".tk-panel");
        const pillRect = document.querySelector(".tk-pill").getBoundingClientRect();
        const panelRect = panel.getBoundingClientRect();
        report({ panel: Boolean(panel), gap: Math.round(panelRect.top - pillRect.bottom),
                 rightAligned: Math.abs(panelRect.right - pillRect.right) < 1,
                 width: Math.round(panelRect.width), left: panelRect.left, right: panelRect.right,
                 viewport: document.documentElement.clientWidth });
      JS
      result = probe(page_html, scenario)
      expect(result).to include("panel" => true, "gap" => 8, "rightAligned" => true, "width" => 320)
      narrow = probe(page_html, scenario, frame_width: 340)
      expect(narrow["panel"]).to be true
      expect(narrow["viewport"]).to eq 340
      expect(narrow["left"]).to be >= 0
      expect(narrow["right"]).to be <= 340
      expect(narrow["rightAligned"]).to be true
    end
  end

  requirement "talk は、一覧が出ている間に、右上のボタンか一覧の外を押すと、一覧を閉じる" do
    it "ボタンをもう一度押すと閉じ、一覧の外を押しても閉じる" do
      result = probe(page_html, <<~JS)
        const start = pageText().indexOf("本文の");
        window.talkReceive({ type: "comments", comments: [{ id: "k1", quote: "本文の", start, end: start + 3, text: "あい" }] });
        document.querySelector(".tk-pill").click();
        const opened = { panel: document.querySelector(".tk-panel") !== null, on: document.querySelector(".tk-pill").classList.contains("on") };
        document.querySelector(".tk-pill").click();
        const closedByPill = { panel: document.querySelector(".tk-panel") !== null, on: document.querySelector(".tk-pill").classList.contains("on") };
        document.querySelector(".tk-pill").click();
        document.body.dispatchEvent(new MouseEvent("click", { bubbles: true }));
        document.querySelector(".tk-pill").click();
        const pillRect = document.querySelector(".tk-pill").getBoundingClientRect();
        const panelRect = document.querySelector(".tk-panel").getBoundingClientRect();
        const gapPoint = document.elementFromPoint(panelRect.left + 10, (pillRect.bottom + panelRect.top) / 2);
        const leftPoint = document.elementFromPoint(pillRect.left - 10, pillRect.top + pillRect.height / 2);
        const passThrough = Boolean(gapPoint && leftPoint && !gapPoint.closest(".tk-float") && !leftPoint.closest(".tk-float"));
        gapPoint?.dispatchEvent(new MouseEvent("click", { bubbles: true }));
        report({ opened, closedByPill, closedByOutside: document.querySelector(".tk-panel") === null,
                 onAfterOutside: document.querySelector(".tk-pill").classList.contains("on"),
                 passThrough, closedByGap: document.querySelector(".tk-panel") === null });
      JS
      expect(result).to eq("opened" => { "panel" => true, "on" => true },
                           "closedByPill" => { "panel" => false, "on" => false },
                           "closedByOutside" => true, "onAfterOutside" => false,
                           "passThrough" => true, "closedByGap" => true)
    end
  end

  requirement "talk は、一覧の1件に、選んだ文を1行（はみ出す分は … にする）と、書いた文を2行まで出す" do
    it "選んだ文を1行で省略し、書いた文を2行に限る" do
      result = probe(page_html, <<~JS)
        const start = pageText().indexOf("本文の");
        const long = "長いコメントです。".repeat(12);
        window.talkReceive({ type: "comments", comments: [{ id: "k1", quote: "本文の段落です", start, end: start + 7, text: long }] });
        document.querySelector(".tk-pill").click();
        const item = document.querySelector(".tk-item");
        const quote = getComputedStyle(item.querySelector(".tk-quote"));
        const text = item.querySelector(".tk-text");
        const comment = getComputedStyle(text);
        const twoLines = parseFloat(comment.lineHeight);
        report({ quote: [quote.whiteSpace, quote.overflow, quote.textOverflow],
                 comment: [comment.webkitLineClamp, comment.overflow,
                           text.clientHeight > twoLines && text.clientHeight <= twoLines * 2 + 1],
                 quoteText: item.querySelector(".tk-quote")?.textContent ?? null,
                 text: text.textContent });
      JS
      expect(result["quote"]).to eq ["nowrap", "hidden", "ellipsis"]
      expect(result["comment"]).to eq ["2", "hidden", true]
      expect(result["quoteText"]).to eq "本文の段落です"
      expect(result["text"]).to eq "長いコメントです。" * 12
    end
  end

  requirement "talk は、一覧の1件を押すと、付けた所のカードへページを動かし、一覧を閉じる" do
    it "押した1件のカードを画面に入れ、一覧を閉じる" do
      result = probe(page_html, <<~JS)
        Element.prototype.scrollIntoView = function () { window.__movedTo = this; };
        const start = pageText().indexOf("本文の");
        window.talkReceive({ type: "comments", comments: [{ id: "k1", quote: "本文の", start, end: start + 3, text: "あい" }] });
        document.querySelector(".tk-pill").click();
        document.querySelector(".tk-item").click();
        report({ moved: window.__movedTo?.classList.contains("tk-card") ?? false,
                 panel: document.querySelector(".tk-panel") !== null, pill: Boolean(document.querySelector(".tk-pill")) });
      JS
      expect(result).to eq("moved" => true, "panel" => false, "pill" => true)
    end
  end

  requirement "talk は、一覧の1件にマウスを重ねると「Delete」のボタンを出し、押すとコメントを消して、一覧は開いたままにする" do
    it "重ねた時だけ Delete を出し、押すとカードを消して一覧を開いたままにする" do
      result = probe(page_html, <<~JS)
        Element.prototype.scrollIntoView = function () { window.__movedTo = this; };
        const text = pageText();
        const start = text.indexOf("本文の");
        window.talkReceive({ type: "comments", comments: [
          { id: "k1", quote: "本文の", start, end: start + 3, text: "一つ目" },
          { id: "k2", quote: "段落で", start: start + 3, end: start + 6, text: "二つ目" },
        ] });
        document.querySelector(".tk-pill").click();
        const item = document.querySelector(".tk-item");
        const remove = item.querySelector(".tk-button");
        const before = getComputedStyle(remove).visibility;
        item.dispatchEvent(new MouseEvent("mouseenter"));
        const hovered = { class: item.classList.contains("hover"), visibility: getComputedStyle(remove).visibility };
        remove.click();
        report({ before, hovered, cards: document.querySelectorAll(".tk-card").length,
                 panel: document.querySelector(".tk-panel") !== null,
                 count: document.querySelector(".tk-pill b")?.textContent ?? null,
                 moved: Boolean(window.__movedTo) });
      JS
      expect(result).to eq("before" => "hidden", "hovered" => { "class" => true, "visibility" => "visible" },
                           "cards" => 1, "panel" => true, "count" => "1", "moved" => false)
    end

    it "開いたまま件数が変わっても一覧を保ち、最後の1件を消すとボタンごと消える" do
      result = probe(page_html, <<~JS)
        const text = pageText();
        const start = text.indexOf("本文の");
        window.talkReceive({ type: "comments", comments: [
          { id: "k1", quote: "本文の", start, end: start + 3, text: "一つ目" },
          { id: "k2", quote: "段落で", start: start + 3, end: start + 6, text: "二つ目" },
        ] });
        document.querySelector(".tk-pill").click();
        document.querySelector(".tk-item .tk-button").click();
        const afterOne = { panel: document.querySelector(".tk-panel") !== null, count: document.querySelector(".tk-pill b")?.textContent ?? null };
        document.querySelector(".tk-item .tk-button").click();
        report({ afterOne, afterLast: { hidden: document.querySelector(".tk-float").hidden,
                                        pill: document.querySelector(".tk-pill") !== null,
                                        panel: document.querySelector(".tk-panel") !== null } });
      JS
      expect(result).to eq("afterOne" => { "panel" => true, "count" => "1" },
                           "afterLast" => { "hidden" => true, "pill" => false, "panel" => false })
    end
  end

  requirement "talk は、一覧が画面の高さに収まらない場合、一覧の中だけをスクロールさせる" do
    it "件数が多い時は、一覧に高さの上限を設けて中だけをスクロールする" do
      result = probe(page_html("本文です。"), <<~JS)
        const comments = Array.from({ length: 25 }, (_, index) => ({ id: `k${index}`, quote: "本文です", start: 0, end: 4, text: `コメント${index}\n二行目` }));
        window.talkReceive({ type: "comments", comments });
        document.querySelector(".tk-pill").click();
        const panel = document.querySelector(".tk-panel");
        const style = getComputedStyle(panel);
        const rect = panel.getBoundingClientRect();
        panel.scrollTop = 120;
        report({ overflowY: style.overflowY, overscroll: style.overscrollBehavior,
                 scrolls: panel.scrollHeight > panel.clientHeight,
                 scrolled: panel.scrollTop > 0, bottomInside: rect.bottom <= innerHeight, pageY: window.scrollY });
      JS
      expect(result).to eq("overflowY" => "auto", "overscroll" => "contain", "scrolls" => true,
                           "scrolled" => true, "bottomInside" => true, "pageY" => 0)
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
        report({ cards: cards.length, quote: card.querySelector(".tk-quote")?.textContent ?? null,
                 text: card.querySelector(".tk-text")?.textContent ?? null,
                 atEnd: card === document.body.lastElementChild });
      JS
      expect(result).to eq("cards" => 1, "quote" => "消えた文", "text" => "書いた", "atEnd" => true)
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

    it "「Save」の保存に失敗すると、欄に文を残して保存できませんでしたと出す" do
      result = probe(page_html, <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        click("Comment");
        type(document.querySelector(".tk-field"), "残す文");
        click("Save");
        const revision = window.__sent.filter((message) => message.type === "save").at(-1).revision;
        window.talkReceive({ type: "save_failed", revision });
        const card = document.querySelector(".tk-card");
        report({ field: card.querySelector(".tk-field")?.innerText ?? null,
                 error: card.querySelector(".tk-error")?.textContent ?? null });
      JS
      expect(result).to eq("field" => "残す文", "error" => "保存できませんでした")
    end

    it "「Delete」の保存に失敗すると、カードを戻し、欄に文を残して保存できませんでしたと出す" do
      result = probe(page_html, <<~JS)
        const paragraph = find("p", "本文の段落");
        const text = pageText();
        const start = text.indexOf("本文の");
        window.talkReceive({ type: "comments", comments: [{ id: "k1", quote: "本文の", start, end: start + 3, text: "残す文" }] });
        click("Delete");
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

    it "remove の後で残したカードの保存に失敗すると、残した全部のカードに保存できませんでしたと出す" do
      result = probe(page_html, <<~JS)
        const text = pageText();
        const start = text.indexOf("本文の");
        window.talkReceive({ type: "comments", comments: [
          { id: "k1", quote: "本文の", start, end: start + 3, text: "書き足し一" },
          { id: "k2", quote: "段落で", start: start + 3, end: start + 6, text: "書き足し二" },
        ] });
        window.talkReceive({ type: "remove", comments: [{ id: "k1", text: "送った一" }, { id: "k2", text: "送った二" }] });
        const revision = window.__sent.filter((message) => message.type === "save").at(-1).revision;
        window.talkReceive({ type: "save_failed", revision });
        report({ cards: document.querySelectorAll(".tk-card").length,
                 errors: [...document.querySelectorAll(".tk-card .tk-error")].map((node) => node.textContent) });
      JS
      expect(result).to eq("cards" => 2, "errors" => ["保存できませんでした", "保存できませんでした"])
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

    it "前に書かれた報告のページの Escape でも、欄の中では窓を閉じない" do
      preload = "<script>window.__sent=[];window.talkSend=(m)=>window.__sent.push(JSON.parse(m));#{File.read(PAGE_SCRIPT)}</script>"
      old_html = page_html.sub(/<script>addEventListener\("keydown".*?<\/script>/,
                               "#{preload}<script>addEventListener(\"keydown\",(e)=>{if(e.key===\"Escape\")window.close()},true)</script>")
      result = probe(old_html, <<~JS, script: false)
        window.close = () => { window.__closed = true; };
        window.talkReceive({ type: "comments", comments: [] });
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        click("Comment");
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
        click("Comment");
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

  requirement "talk は、コメントを付けた質問の表が隠れている間、一覧の1件に「別の質問の表にあります」と出し、押してもページを動かさない" do
    it "表を隠すとカードも隠れ、一覧の1件は注記を出して押しても動かない" do
      result = probe(page_html("本文です。", questions: [choice_question("一つ目"), choice_question("二つ目")]), <<~JS)
        Element.prototype.scrollIntoView = function () { window.__movedTo = this; };
        window.talkReceive({ type: "comments", comments: [] });
        const section = document.querySelector('.talk-choice[data-question="2"]');
        const paragraph = [...section.querySelectorAll("p")].find((node) => node.textContent.includes("例:"));
        selectText(paragraph, 0, 2);
        click("Comment");
        type(document.querySelector(".tk-field"), "表へのコメント");
        click("Save");
        document.querySelector(".tk-pill").click();
        const before = { hidden: document.querySelector(".tk-card").hidden,
                         note: document.querySelector(".tk-item").textContent.includes("別の質問の表にあります") };
        location.hash = "#talk-question-1";
        dispatchEvent(new HashChangeEvent("hashchange"));
        const item = document.querySelector(".tk-item");
        const after = { hidden: document.querySelector(".tk-card").hidden,
                        note: item?.textContent.includes("別の質問の表にあります") ?? false,
                        buttons: buttonsIn(item).map((node) => node.textContent) };
        item.click();
        report({ before, after, moved: Boolean(window.__movedTo), panel: document.querySelector(".tk-panel") !== null });
      JS
      expect(result).to eq("before" => { "hidden" => false, "note" => false },
                           "after" => { "hidden" => true, "note" => true, "buttons" => ["Delete"] },
                           "moved" => false, "panel" => true)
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

  requirement "talk は、欄に文字カーソルがある間、端末のカーソルを欄の文字カーソルの所に置き続ける" do
    it "位置を受け取ると端末へ行と桁を書き、描き直しの後も書き続け、行と桁をページにも送る" do
      folder = sandbox.folder("report")
      url = report_files(folder, "first")
      bridge = ready_bridge_pty(folder, url, rows: 24, cols: 80)
      grid = evaluate_messages(bridge[:fake]).find { it.first["type"] == "caret_grid" }.first
      expect(grid).to eq("type" => "caret_grid", "rows" => 24, "cols" => 80)
      emit_events(bridge[:fake], binding_event(message: { type: "caret", at: { "x" => 0.5, "y" => 0.5 } }))
      out = read_tty(bridge[:master], seconds: 0.45)
      expect(out.scan("\e[13;41H").size).to be >= 2
      bridge[:master].winsize = [20, 60]
      emit_events(bridge[:fake], binding_event(message: { type: "caret", at: { "x" => 0.5, "y" => 0.5 } }))
      wait_for { evaluate_messages(bridge[:fake]).any? { it.first["type"] == "caret_grid" && it.first["rows"] == 20 } }
      emit_events(bridge[:fake], binding_event(message: { type: "caret", at: { "x" => 0.5, "y" => 0.5 } }))
      expect(read_tty(bridge[:master], seconds: 1.0, until_text: "\e[11;31H")).to include("\e[11;31H")
    end
  end

  requirement "talk は、端末のカーソルの行の真ん中と欄の文字カーソルの真ん中の上下のずれを2px以内にする" do
    it "欄の文字カーソルの真ん中を端末の行の真ん中に合わせ、位置を送る" do
      result = probe(page_html, <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        window.talkReceive({ type: "caret_grid", rows: 24, cols: 80 });
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        click("Comment");
        const field = document.querySelector(".tk-field");
        type(field, "あいうえお");
        const node = field.firstChild;
        const range = document.createRange();
        range.setStart(node, 2);
        range.setEnd(node, 2);
        const selection = getSelection();
        selection.removeAllRanges();
        selection.addRange(range);
        document.dispatchEvent(new Event("selectionchange"));
        const caret = window.__sent.filter((message) => message.type === "caret").at(-1);
        const box = getSelection().getRangeAt(0).getBoundingClientRect();
        const cell = innerHeight / 24;
        const center = box.top + box.height / 2;
        const row = Math.min(23, Math.max(0, Math.floor(center / cell)));
        report({ at: caret?.at ?? null, diff: Math.abs(center - (row + 0.5) * cell),
                 sentDiff: caret ? Math.abs(caret.at.y * innerHeight - (Math.floor(caret.at.y * 24) + 0.5) * cell) : null,
                 xDiff: caret ? Math.abs(caret.at.x - box.left / innerWidth) : null });
      JS
      expect(result["at"]).not_to be_nil
      expect(result["diff"]).to be <= 2
      expect(result["sentDiff"]).to be <= 2
      expect(result["xDiff"]).to be < 1e-6
    end
  end

  requirement "talk は、欄の文が2行以上ある場合も、文字カーソルのある行に上下2pxのずれで端末のカーソルを置く" do
    it "2行目の文字カーソルを、2行目に当たる行の真ん中に合わせる" do
      result = probe(page_html, <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        window.talkReceive({ type: "caret_grid", rows: 24, cols: 80 });
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        click("Comment");
        const field = document.querySelector(".tk-field");
        type(field, "一行目\\n二行目");
        const first = document.createRange();
        first.setStart(field.firstChild, 0);
        first.setEnd(field.firstChild, 0);
        const firstBox = first.getBoundingClientRect();
        const node = field.childNodes[field.childNodes.length - 1];
        const range = document.createRange();
        range.setStart(node, node.length);
        range.setEnd(node, node.length);
        const selection = getSelection();
        selection.removeAllRanges();
        selection.addRange(range);
        document.dispatchEvent(new Event("selectionchange"));
        const caret = window.__sent.filter((message) => message.type === "caret").at(-1);
        const box = getSelection().getRangeAt(0).getBoundingClientRect();
        const cell = innerHeight / 24;
        const center = box.top + box.height / 2;
        report({ at: caret?.at ?? null, firstCenter: firstBox.top + firstBox.height / 2, center,
                 diff: caret ? Math.abs(center - (Math.floor(caret.at.y * 24) + 0.5) * cell) : null });
      JS
      expect(result["at"]).not_to be_nil
      expect(result["center"]).to be > result["firstCenter"] + 5
      expect(result["diff"]).to be <= 2
    end

    it "選択の端が欄の要素にある場合も、末尾の行に合わせる" do
      result = probe(page_html, <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        window.talkReceive({ type: "caret_grid", rows: 24, cols: 80 });
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        click("Comment");
        const field = document.querySelector(".tk-field");
        type(field, "一行目\\n二行目");
        const node = field.childNodes[field.childNodes.length - 1];
        const range = document.createRange();
        range.selectNodeContents(field);
        range.collapse(false);
        const selection = getSelection();
        selection.removeAllRanges();
        selection.addRange(range);
        document.dispatchEvent(new Event("selectionchange"));
        const caret = window.__sent.filter((message) => message.type === "caret").at(-1);
        const lastRange = document.createRange();
        lastRange.setStart(node, node.length);
        lastRange.setEnd(node, node.length);
        const lastBox = lastRange.getBoundingClientRect();
        const center = lastBox.top + lastBox.height / 2;
        report({ at: caret ? caret.at : "missing", elementBoundary: range.startContainer === field,
                 diff: caret ? Math.abs(caret.at.y * innerHeight - center) : null });
      JS
      expect(result["elementBoundary"]).to be true
      expect(result["at"]).not_to eq("missing")
      expect(result["diff"]).to be <= 2
    end

    it "編集で開いた2行の欄の末尾の文字に合わせる" do
      result = probe(page_html, <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        window.talkReceive({ type: "caret_grid", rows: 24, cols: 80 });
        const text = pageText();
        const start = text.indexOf("本文の");
        window.talkReceive({ type: "comments", comments: [{ id: "k1", quote: "本文の", start, end: start + 3, text: "一行目\\n二行目" }] });
        click("Edit", document.querySelector(".tk-card"));
        const field = document.querySelector(".tk-field");
        const node = field.firstChild;
        const at = node.data.indexOf("二行目");
        const probe = document.createRange();
        probe.setStart(node, at + 1);
        probe.setEnd(node, at + 1);
        const probeBox = probe.getBoundingClientRect();
        const caret = window.__sent.filter((message) => message.type === "caret").at(-1);
        report({ at: caret ? caret.at : "missing",
                 diff: caret ? Math.abs(caret.at.y * innerHeight - (probeBox.top + probeBox.height / 2)) : null });
      JS
      expect(result["at"]).not_to eq("missing")
      expect(result["diff"]).to be <= 2
    end
  end

  requirement "talk は、欄で改行した文字の無い行の先頭にカーソルがある間、変換中の文字を文字の無い行の先頭に出す" do
    it "文の終わりで改行、続けて2回改行、文の途中の空の行、1行目が空の4つの場面で、文字の無い行の位置を、同じ行に1文字入れた時の位置と2px以内にする" do
      result = probe(page_html, <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        window.talkReceive({ type: "caret_grid", rows: 24, cols: 80 });
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        click("Comment");
        const field = document.querySelector(".tk-field");
        const insert = (text) => document.execCommand("insertText", false, text);
        const enter = () => document.execCommand("insertLineBreak");
        const putCaret = (node, offset) => {
          const range = document.createRange();
          range.setStart(node, offset);
          range.setEnd(node, offset);
          const selection = getSelection();
          selection.removeAllRanges();
          selection.addRange(range);
          document.dispatchEvent(new Event("selectionchange"));
        };
        const lastCaret = () => {
          const message = window.__sent.filter((item) => item.type === "caret").at(-1);
          return message && message.at ? { x: message.at.x * innerWidth, y: message.at.y * innerHeight } : null;
        };
        const measure = (setUp) => {
          field.innerHTML = "";
          field.style.marginTop = "";
          field.focus();
          const range = document.createRange();
          range.selectNodeContents(field);
          range.collapse(false);
          const selection = getSelection();
          selection.removeAllRanges();
          selection.addRange(range);
          setUp();
          document.dispatchEvent(new Event("selectionchange"));
          const empty = lastCaret();
          insert("あ");
          const caret = getSelection().getRangeAt(0);
          const charRange = document.createRange();
          charRange.setStart(caret.startContainer, caret.startOffset - 1);
          charRange.setEnd(caret.startContainer, caret.startOffset);
          const box = charRange.getBoundingClientRect();
          return { empty, char: { left: box.left, center: box.top + box.height / 2 } };
        };
        report({
          "文の終わりで改行": measure(() => { insert("あいう"); enter(); }),
          "続けて2回改行": measure(() => { insert("あいう"); enter(); enter(); }),
          "文の途中の空の行": measure(() => {
            insert("あいうえお");
            putCaret(field.firstChild, 1);
            enter();
            enter();
            putCaret(field.childNodes[2], 0);
          }),
          "1行目が空": measure(() => {
            insert("あいう");
            putCaret(field.firstChild, 0);
            enter();
            putCaret(field.firstChild, 0);
          }),
        });
      JS
      result.each do |scene, measured|
        expect(measured["empty"]).not_to be_nil, "#{scene}: カーソルの位置が送られていない"
        expect((measured["empty"]["x"] - measured["char"]["left"]).abs).to be <= 2, "#{scene}: 左右のずれ"
        expect((measured["empty"]["y"] - measured["char"]["center"]).abs).to be <= 2, "#{scene}: 上下のずれ"
      end
    end
  end

  requirement "talk は、欄の文字カーソルが少しずつスクロールしても、欄の余白を1行の高さの範囲に保つ" do
    it "5pxずつ10回スクロールしても、欄の余白は行の半分ほどに収まり、欄はページと一緒に動く" do
      body = "本文の段落です。\n\n#{(1..80).map { |number| "段落#{number}の文です。" }.join("\n\n")}"
      result = probe(page_html(body), <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        window.talkReceive({ type: "caret_grid", rows: 24, cols: 80 });
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        click("Comment");
        const field = document.querySelector(".tk-field");
        type(field, "あいう");
        const baseMargin = parseFloat(getComputedStyle(field).marginTop) || 0;
        const startTop = field.getBoundingClientRect().top;
        const offsets = [];
        for (let index = 0; index < 10; index += 1) {
          window.scrollBy(0, 5);
          dispatchEvent(new Event("scroll"));
          offsets.push(parseFloat(field.style.marginTop) - baseMargin);
        }
        report({ maxOffset: Math.max(...offsets.map(Math.abs)), cell: innerHeight / 24,
                 moved: Math.abs(field.getBoundingClientRect().top - startTop) });
      JS
      expect(result["maxOffset"]).to be <= result["cell"] / 2 + 2
      expect(result["moved"]).to be > 20
    end
  end

  requirement "talk は、端末のカーソルを置く桁を、欄の文字カーソルの左の端に一番近い桁にする" do
    it "左の端に近い方の桁を選び、丸めで隣の桁になる位置でも近い方を取る" do
      folder = sandbox.folder("report")
      url = report_files(folder, "first")
      bridge = ready_bridge_pty(folder, url, rows: 24, cols: 80)
      emit_events(bridge[:fake], binding_event(message: { type: "caret", at: { "x" => 2.6 / 80, "y" => 0.5 } }))
      expect(read_tty(bridge[:master], seconds: 1.0, until_text: "\e[13;4H")).to include("\e[13;4H")
      emit_events(bridge[:fake], binding_event(message: { type: "caret", at: { "x" => 2.4 / 80, "y" => 0.5 } }))
      expect(read_tty(bridge[:master], seconds: 1.0, until_text: "\e[13;3H")).to include("\e[13;3H")
    end
  end

  requirement "talk は、欄の文字カーソルが動くと、端末のカーソルを動いた後の所へ置き直す" do
    it "書き足し、スクロール、大きさの変更で新しい位置を送る" do
      body = "本文の段落です。\n\n#{(1..80).map { |number| "段落#{number}の文です。" }.join("\n\n")}"
      result = probe(page_html(body), <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        window.talkReceive({ type: "caret_grid", rows: 24, cols: 80 });
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        click("Comment");
        const field = document.querySelector(".tk-field");
        type(field, "最初の長い文を書いて折り返させるための文です。");
        const carets = () => window.__sent.filter((message) => message.type === "caret");
        const first = carets().at(-1);
        type(field, "最初の長い文を書いて折り返させるための文です。\\n次の行");
        const node = field.childNodes[field.childNodes.length - 1];
        const range = document.createRange();
        range.setStart(node, node.length);
        range.setEnd(node, node.length);
        const selection = getSelection();
        selection.removeAllRanges();
        selection.addRange(range);
        document.dispatchEvent(new Event("selectionchange"));
        const moved = carets().at(-1);
        window.scrollBy(0, 20);
        dispatchEvent(new Event("scroll"));
        const scrolled = carets().at(-1);
        const beforeResize = carets().length;
        const beforeResizeY = scrolled ? scrolled.at.y : null;
        document.body.style.width = "300px";
        dispatchEvent(new Event("resize"));
        const afterResizeMsg = carets().at(-1);
        report({ first: first ? first.at : "missing", moved: moved ? moved.at : "missing",
                 scrolled: scrolled ? scrolled.at : "missing", beforeResize, afterResize: carets().length,
                 resizeY: afterResizeMsg ? afterResizeMsg.at.y : null, beforeResizeY });
      JS
      expect(result["first"]).not_to be_nil
      expect(result["moved"]).not_to be_nil
      expect(result["moved"]["y"]).to be > result["first"]["y"]
      expect(result["scrolled"]["y"]).not_to be_within(1e-4).of(result["moved"]["y"])
      expect(result["afterResize"]).to be > result["beforeResize"]
      expect(result["resizeY"]).not_to be_within(1e-4).of(result["beforeResizeY"])
    end

    it "新しい位置を受け取ると、端末にも新しい行と桁を書く" do
      folder = sandbox.folder("report")
      url = report_files(folder, "first")
      bridge = ready_bridge_pty(folder, url, rows: 24, cols: 80)
      emit_events(bridge[:fake], binding_event(message: { type: "caret", at: { "x" => 0.5, "y" => 0.5 } }))
      expect(read_tty(bridge[:master], seconds: 1.0, until_text: "\e[13;41H")).to include("\e[13;41H")
      emit_events(bridge[:fake], binding_event(message: { type: "caret", at: { "x" => 0.25, "y" => 0.25 } }))
      expect(read_tty(bridge[:master], seconds: 1.0, until_text: "\e[7;21H")).to include("\e[7;21H")
    end

    it "端末の行の数が変わった合図を受けると、新しい行に合わせ直す" do
      result = probe(page_html, <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        window.talkReceive({ type: "caret_grid", rows: 24, cols: 80 });
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        click("Comment");
        const field = document.querySelector(".tk-field");
        type(field, "あいうえお");
        const carets = () => window.__sent.filter((message) => message.type === "caret");
        const beforeCols = carets().length;
        window.talkReceive({ type: "caret_grid", rows: 24, cols: 60 });
        const afterCols = carets().length;
        window.talkReceive({ type: "caret_grid", rows: 13, cols: 80 });
        const caret = carets().at(-1);
        const box = field.getBoundingClientRect();
        const cell = innerHeight / 13;
        const range = document.createRange();
        range.setStart(field.firstChild, 5);
        range.setEnd(field.firstChild, 5);
        const selection = getSelection();
        selection.removeAllRanges();
        selection.addRange(range);
        const caretBox = selection.getRangeAt(0).getBoundingClientRect();
        const center = caretBox.top + caretBox.height / 2;
        report({ at: caret ? caret.at : "missing", diff: caret ? Math.abs(center - (Math.floor(caret.at.y * 13) + 0.5) * cell) : null,
                 beforeCols, afterCols, fieldTop: box.top });
      JS
      expect(result["at"]).not_to eq("missing")
      expect(result["diff"]).to be <= 2
      expect(result["afterCols"]).to be > result["beforeCols"]
    end
  end

  requirement "talk は、欄の文字カーソルが画面の外にある間、端末のカーソルを動かさない" do
    it "画面の外へスクロールすると null を送り、戻ると位置を送る" do
      body = "本文の段落です。\n\n#{(1..80).map { |number| "段落#{number}の文です。" }.join("\n\n")}"
      result = probe(page_html(body), <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        window.talkReceive({ type: "caret_grid", rows: 24, cols: 80 });
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        click("Comment");
        const field = document.querySelector(".tk-field");
        type(field, "あいう");
        const carets = () => window.__sent.filter((message) => message.type === "caret");
        const insideMsg = carets().at(-1);
        const inside = insideMsg ? insideMsg.at : "missing";
        window.scrollTo(0, 400);
        dispatchEvent(new Event("scroll"));
        const outsideMsg = carets().at(-1);
        const outside = outsideMsg ? outsideMsg.at : "missing";
        window.scrollTo(0, 0);
        dispatchEvent(new Event("scroll"));
        const backMsg = carets().at(-1);
        const back = backMsg ? backMsg.at : "missing";
        report({ inside, outside, back });
      JS
      expect(result["inside"]).not_to be_nil
      expect(result["outside"]).to be_nil
      expect(result["back"]).not_to be_nil
    end

    it "null を受け取ると、端末への書き込みをやめる" do
      folder = sandbox.folder("report")
      url = report_files(folder, "first")
      bridge = ready_bridge_pty(folder, url, rows: 24, cols: 80)
      emit_events(bridge[:fake], binding_event(message: { type: "caret", at: { "x" => 0.2, "y" => 0.2 } }))
      expect(read_tty(bridge[:master], seconds: 1.0, until_text: "\e[5;17H")).to include("\e[5;17H")
      emit_events(bridge[:fake], binding_event(message: { type: "caret", at: nil }))
      sleep 0.12
      read_tty(bridge[:master], seconds: 0.06)
      expect(read_tty(bridge[:master], seconds: 0.25)).to eq ""
    end
  end

  requirement "talk は、欄から出ると、端末のカーソルを動かすのをやめる" do
    it "欄から離れると null を送り、欄に付けた余白を元に戻す" do
      result = probe(page_html, <<~JS)
        window.talkReceive({ type: "comments", comments: [] });
        window.talkReceive({ type: "caret_grid", rows: 13, cols: 80 });
        const paragraph = find("p", "本文の段落");
        selectText(paragraph, 0, 3);
        click("Comment");
        const field = document.querySelector(".tk-field");
        type(field, "あいう");
        const shifted = field.style.marginTop;
        field.blur();
        field.dispatchEvent(new FocusEvent("focusout", { bubbles: true }));
        const last = window.__sent.filter((message) => message.type === "caret").at(-1);
        report({ shifted, last: last ? last.at : "missing", margin: field.style.marginTop });
      JS
      expect(result["shifted"]).not_to eq ""
      expect(result["last"]).to be_nil
      expect(result["margin"]).to eq ""
    end
  end

  requirement "位置が0以上1以下の数でない場合、talk は、端末に何も書かない" do
    it "文字列や範囲の外の位置や欠けた位置では、端末に何も書かない" do
      folder = sandbox.folder("report")
      url = report_files(folder, "first")
      bridge = start_bridge_pty(folder, url, rows: 24, cols: 80)
      bad = [{ "x" => "0.5", "y" => 0.5 }, { "x" => 0.5, "y" => 1.1 }, { "x" => -0.1, "y" => 0.5 }, { "y" => 0.5 }, nil]
      emit_events(bridge[:fake], context_event, *bad.map { |at| binding_event(message: { type: "caret", at: at }) })
      sleep 0.3
      expect(read_tty(bridge[:master], seconds: 0.1)).to eq ""
      expect(evaluate_messages(bridge[:fake])).to eq []
    end

    it "正しい位置の後に範囲外の位置が届いたら、書き込みをやめる" do
      folder = sandbox.folder("report")
      url = report_files(folder, "first")
      bridge = ready_bridge_pty(folder, url, rows: 24, cols: 80)
      emit_events(bridge[:fake], binding_event(message: { type: "caret", at: { "x" => 0.5, "y" => 0.5 } }))
      expect(read_tty(bridge[:master], seconds: 1.0, until_text: "\e[13;41H")).to include("\e[13;41H")
      emit_events(bridge[:fake], binding_event(message: { type: "caret", at: { "x" => 1.2, "y" => 0.5 } }))
      sleep 0.12
      read_tty(bridge[:master], seconds: 0.06)
      expect(read_tty(bridge[:master], seconds: 0.25)).to eq ""
    end
  end

  requirement "talk は、ページが渡した報告と同じフォルダの報告のページでない間、位置を捨てて端末に何も書かない" do
    it "外のサイトや別のフォルダのページから届いた位置は捨てる" do
      folder = sandbox.folder("report")
      other = sandbox.folder("other")
      report_files(folder, "first")
      other_url = report_files(other, "second")
      bridge = start_bridge_pty(folder, "https://example.com/page.html", rows: 24, cols: 80)
      emit_events(bridge[:fake], context_event,
                  binding_event(message: { type: "caret", at: { "x" => 0.5, "y" => 0.5 } }),
                  navigated_event(other_url),
                  binding_event(message: { type: "caret", at: { "x" => 0.5, "y" => 0.5 } }))
      sleep 0.3
      expect(read_tty(bridge[:master], seconds: 0.1)).to eq ""
      expect(evaluate_messages(bridge[:fake])).to eq []
    end

    it "報告のページから外のサイトへ移ったら、続けていた書き込みをやめる" do
      folder = sandbox.folder("report")
      url = report_files(folder, "first")
      bridge = ready_bridge_pty(folder, url, rows: 24, cols: 80)
      emit_events(bridge[:fake], binding_event(message: { type: "caret", at: { "x" => 0.5, "y" => 0.5 } }))
      expect(read_tty(bridge[:master], seconds: 1.0, until_text: "\e[13;41H")).to include("\e[13;41H")
      emit_events(bridge[:fake], navigated_event("https://example.com/"))
      sleep 0.12
      read_tty(bridge[:master], seconds: 0.06)
      expect(read_tty(bridge[:master], seconds: 0.25)).to eq ""
    end
  end

  requirement "talk は、別のページに切り替わったら、前のページの欄の位置を書き続けない" do
    it "もう1つのページがつながったら、前のページのタイマーを止める" do
      folder = sandbox.folder("report")
      url = report_files(folder, "first")
      bridge = ready_bridge_pty(folder, url, rows: 24, cols: 80)
      emit_events(bridge[:fake], binding_event(message: { type: "caret", at: { "x" => 0.5, "y" => 0.5 } }))
      expect(read_tty(bridge[:master], seconds: 1.0, until_text: "\e[13;41H")).to include("\e[13;41H")
      emit_events(bridge[:fake], { "method" => "Target.attachedToTarget",
                                  "params" => { "sessionId" => "S2", "targetInfo" => { "type" => "page", "targetId" => "T2", "url" => "https://example.com/" } } })
      wait_for { bridge_log(bridge[:fake]).any? { it["sessionId"] == "S2" } }
      sleep 0.12
      read_tty(bridge[:master], seconds: 0.06)
      expect(read_tty(bridge[:master], seconds: 0.25)).to eq ""
    end
  end
end
