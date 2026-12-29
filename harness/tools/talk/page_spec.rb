require "cgi/escape"
require_relative "../../test/spec_helper"
require_relative "../../test/sandbox"
require_relative "page"

RSpec.part do
  let(:sandbox) { Sandbox.new }
  after { sandbox.cleanup }

  let(:chrome_app) { "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" }

  let(:markdown) do
    long = "長い段落の文。" * 40
    code = ["```", "x" * 300, "```"]
    [
      "## #{long}", "",
      long, "",
      "- #{long}", "", *code.map { "  #{it}" }, "",
      "1. #{long}", "",
      "> #{long}", ">", "> | a | b |", "> |---|---|", "> | c | d |", "",
      "| 列 | 中身 |", "|---|---|", "| 一 | #{long} |", "",
      *code,
    ].join("\n")
  end

  let(:fragment) do
    dot = "data:image/svg+xml;base64,#{['<svg xmlns="http://www.w3.org/2000/svg" width="100" height="50"/>'].pack('m0')}"
    %(<div id="row" style="display:flex"><div style="flex:1">左</div><div style="flex:1">右</div></div>) +
      %(<svg id="figure" viewBox="0 0 10 1" style="display:block"></svg><img id="dot" src="#{dot}">)
  end

  let(:page) { Talk::Page.new(title: "幅の見本", body: markdown, html_file: sandbox.write("fragment.html", fragment)).render.html }

  MEASURED = {
    "text" => ["h1", ".talk-body>h2", ".talk-body>p", ".talk-body>ul", ".talk-body>ol", ".talk-body>blockquote"],
    "wide" => [".talk-body>table", ".talk-body>pre", "#row", "#figure"],
    "nested" => ["li pre", "blockquote table"],
    "image" => ["#dot"],
  }

  def boxes_at(*widths)
    probe = <<~HTML
      <!doctype html><html><body style="margin:0"><iframe style="border:0;height:4000px;width:#{widths.first}px" srcdoc="#{CGI.escapeHTML(page)}"></iframe>
      <script>
      addEventListener("load", () => {
        const frame = document.querySelector("iframe")
        const found = #{widths.to_json}.map((width) => {
          frame.style.width = width + "px"
          const box = (selector) => { const r = frame.contentDocument.querySelector(selector).getBoundingClientRect(); return [Math.round(r.left), Math.round(r.width)] }
          return Object.fromEntries(Object.entries(#{MEASURED.to_json}).map(([kind, list]) => [kind, list.map(box)]))
        })
        document.body.dataset.found = encodeURIComponent(JSON.stringify(found))
      })
      </script></body></html>
    HTML
    file = sandbox.write("probe.html", probe)
    dom = sandbox.run([chrome_app, "--headless=new", "--user-data-dir=#{sandbox.folder('profile')}", "--no-first-run", "--use-mock-keychain",
                       "--hide-scrollbars", "--window-size=1700,900", "--dump-dom", "file://#{file}"]).stdout
    JSON.parse(CGI.unescape(dom[/data-found="([^"]*)"/, 1]))
  end

  def lefts(boxes, kind) = boxes[kind].map(&:first).uniq
  def widths(boxes, kind) = boxes[kind].map(&:last).uniq

  requirement "ページの幅が873〜1248pxの場合、talk は、表・コード・図・横並びを左右24pxの余白まで広げる" do
    it "広げた幅いっぱいにそろえる" do
      boxes_at(873, 1108, 1248).zip([825, 1060, 1200]).each do |boxes, width|
        expect([lefts(boxes, "wide"), widths(boxes, "wide")]).to eq [[24], [width]]
      end
    end
  end

  requirement "ページの幅が872pxより広い場合も、talk は、段落・見出し・箇条書き・引用を824pxより広げない" do
    it "824px で止め、左の端をそろえる" do
      boxes_at(1108, 1248).each { expect([lefts(it, "text"), widths(it, "text")]).to eq [[24], [824]] }
    end
  end

  requirement "箇条書きか引用の中に置いた表とコードを、talk は、824pxの内側に収める" do
    it "外側の箇条書きと引用の幅を超えない" do
      boxes_at(1248).first["nested"].each { |left, width| expect(left + width).to be <= 24 + 824 }
    end
  end

  requirement "ページの幅が872px以下の場合、talk は、段落も表も左右24pxを残した幅に収める" do
    it "文と表を同じ幅にする" do
      boxes_at(480, 866, 872).zip([432, 818, 824]).each do |boxes, width|
        expect([widths(boxes, "text"), widths(boxes, "wide")]).to eq [[width], [width]]
      end
    end
  end

  requirement "開いている間にページの幅が変わった場合、talk は、読み直さずに、変わった後の幅に合わせる" do
    it "同じページを狭めて広げると、表とコードの幅が付いてくる" do
      expect(boxes_at(866, 1028, 480).map { widths(it, "wide") }).to eq [[818], [980], [432]]
    end
  end

  requirement "ページの幅が1248pxより広い場合、talk は、中身を1200pxまでにして真ん中に置く" do
    it "左右に同じ余白を残す" do
      boxes = boxes_at(1600).first
      expect([lefts(boxes, "wide"), widths(boxes, "wide")]).to eq [[200], [1200]]
      expect([lefts(boxes, "text"), widths(boxes, "text")]).to eq [[200], [824]]
    end
  end

  requirement "ページを広げた場合も、talk は、画像を元の大きさより大きくしない" do
    it "幅100pxの画像は100pxのままにする" do
      expect(boxes_at(480, 1600).map { widths(it, "image") }).to eq [[100], [100]]
    end
  end
end
