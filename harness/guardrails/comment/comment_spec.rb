require_relative "../../spec_helper"
require_relative "../../../test/support/comment_sandbox"

RSpec.part do
  let(:sandbox) { CommentSandbox.new }
  after { sandbox.cleanup }

  def sent_back(out, message = nil)
    expect(out).not_to be_nil, message
    expect(out["decision"]).to eq("block"), message
  end

  def passed(out, message = nil) = expect(out).to(be_nil, message)

  requirement "コードに、足されたコメントを残さない" do
    it "コメントを足した Edit を差し戻し、足した行と直す前に書く1行を示す" do
      out = sandbox.edit("/x/a.py", "x = 1", "# 一時的な回避策\nx = 1")
      expect(out["decision"]).to eq "block"
      expect(out["reason"]).to include("- # 一時的な回避策")
      expect(out["reason"]).to start_with("【guardrails/comment】")
      expect(out["reason"]).to include("（guardrails/comment の指摘で直す）")
      expect(out["systemMessage"]).to eq "【guardrails/comment】足されたコメント 1 行を差し戻した"
    end

    it "言語ごとのコメントの記号で見分ける" do
      cases = { "a.sh" => "# 説明", "a.rb" => "  # 説明", "a.ts" => "// 説明", "a.tsx" => "{/* 説明 */}",
                "a.js" => "/**\n * 説明\n */", "a.lua" => "-- 説明" }
      cases.each { |name, comment| sent_back sandbox.edit("/x/#{name}", "", comment), name }
    end

    it "前からあるコメントの言い換えも差し戻す" do
      sent_back sandbox.edit("/x/a.py", "# 古い説明", "# 新しい説明")
    end

    it "コメントを含む新しいファイルの Write を差し戻す" do
      sent_back sandbox.write_tool("/x/a.py", "#!/usr/bin/env python3\n# 説明\n")
    end

    it "Write では、前の中身に無かったコメントだけを差し戻す" do
      out = sandbox.write_tool("/x/a.py", "# 前からある\n# 足した\n", original: "# 前からある\n")
      expect(out["reason"]).to include("足した")
      expect(out["reason"]).not_to include("前からある")
    end

    it "拡張子の無いファイルは shebang で見分ける（Edit では今のファイルの1行目を読む）" do
      script = sandbox.script("wt", "#!/usr/bin/env zsh\n")
      sent_back sandbox.write_tool("/x/wt", "#!/bin/sh\n# 説明\n")
      sent_back sandbox.edit(script, "", "# 説明")
    end

    it "全角の空白で字下げしたコメントも差し戻す" do
      sent_back sandbox.edit("/x/a.rb", "", "\u3000# 説明")
    end
  end

  requirement "外の道具の癖と具体的な例だけは、確かめた上で残せる" do
    it "「理由: 」は1回目だけ、外の道具の癖かを問うて差し戻し、2回目は通す" do
      reason = "// 理由: Safari は 100vh にツールバーを含める"
      first = sandbox.edit("/x/a.ts", "", reason)
      expect(first["decision"]).to eq "block"
      expect(first["reason"]).to start_with("【guardrails/comment】")
      expect(first["reason"]).to include("- #{reason}")
      expect(first["reason"]).to include("自分のコードでは直せない物か確かめる")
      expect(first["reason"]).to include("（guardrails/comment の指摘で直す）")
      sandbox.edit("/x/a.ts", reason, "")
      passed sandbox.edit("/x/a.ts", "", "  #{reason}")
    end

    it "「例: 」は1回目だけ、具体的な例かを問うて差し戻し、2回目は通す" do
      example = "# 例: ~/work/toypo-api"
      first = sandbox.edit("/x/a.sh", "", example)
      expect(first["decision"]).to eq "block"
      expect(first["reason"]).to include("- #{example}")
      expect(first["reason"]).to include("出力や値の具体的な例か確かめる")
      expect(first["reason"]).not_to include("外の道具の癖")
      sandbox.edit("/x/a.sh", example, "")
      passed sandbox.edit("/x/a.sh", "", example)
    end

    it "新しい「例: 」と「理由: 」は、それぞれの問いで差し戻す" do
      out = sandbox.edit("/x/a.py", "", "# 例: 1\n# 理由: A")
      expect(out["reason"]).to include("出力や値の具体的な例か確かめる")
      expect(out["reason"]).to include("自分のコードでは直せない物か確かめる")
      expect(out["systemMessage"]).to eq "【guardrails/comment】足されたコメント 2 行を差し戻した"
    end

    it "確かめ済みの「理由: 」は、別の行・別のファイル・別のセッションには効かない" do
      sandbox.edit("/x/a.py", "", "# 理由: A")
      sent_back sandbox.edit("/x/a.py", "", "# 理由: B")
      sent_back sandbox.edit("/x/b.py", "", "# 理由: A")
      sent_back sandbox.edit("/x/a.py", "", "# 理由: A", session_id: "s2")
    end

    it "差し戻すコメントと新しい「理由: 」は、1つの返事にまとめる" do
      out = sandbox.edit("/x/a.py", "", "# 説明\n# 理由: A")
      expect(out["reason"]).to include("- # 説明")
      expect(out["reason"]).to include("- # 理由: A")
      expect(out["systemMessage"]).to eq "【guardrails/comment】足されたコメント 2 行を差し戻した"
      expect(out["reason"].scan("【guardrails/comment】").size).to eq 1
    end
  end

  requirement "前からあるコメント・道具への指示・文書と設定のファイルの邪魔をしない" do
    it "コメントの無いコードは通す" do
      passed sandbox.edit("/x/a.py", "x = 1", "x = 2  \nurl = 'http://example.com'")
    end

    it "コメントをそのまま残す・動かす・消すのは通す" do
      passed sandbox.edit("/x/a.py", "# 説明\nx = 1", "if y:\n    # 説明\n    x = 2")
      passed sandbox.edit("/x/a.py", "# 説明\nx = 1", "x = 1")
      passed sandbox.write_tool("/x/a.py", "# 説明\n", original: "# 説明\n")
    end

    it "shebang と道具への指示は通す" do
      cases = {
        "a.sh" => ["#!/bin/sh", "# shellcheck disable=SC2086"],
        "a.py" => ["x = 1", "# type: ignore", "# noqa: E501", "# -*- coding: utf-8 -*-"],
        "a.rb" => ["# frozen_string_literal: true", "# rubocop:disable Style/Foo"],
        "a.ts" => ["// eslint-disable-next-line", "/* eslint-disable */", "{/* @ts-expect-error */}",
                   '/// <reference types="vite/client" />']
      }
      cases.each { |name, lines| passed sandbox.edit("/x/#{name}", "", lines.join("\n")), name }
    end

    it "行頭の井桁と波括弧（Ruby の補間）は通す。# { のように空白があればコメントとして差し戻す" do
      passed sandbox.edit("/x/a.rb", "", "text = <<~T\n\#{name}さん\nT")
      sent_back sandbox.edit("/x/a.rb", "", "# {name}の説明")
    end

    it "文書と設定のファイルは見ない" do
      ["a.md", "a.json", "a.yml", "a.toml", ".gitconfig", "Brewfile"].each do |name|
        passed sandbox.write_tool("/x/#{name}", "# 見出し\n// 説明\n"), name
      end
    end
  end

  requirement "使い方を聞かれたら、何に反応し何を返すかを言う" do
    it "--help で、何に反応し何を返すかを出す" do
      expect(sandbox.help_text).to include("PostToolUse")
    end
  end
end
