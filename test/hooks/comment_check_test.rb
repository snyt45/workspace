require "minitest/autorun"
require_relative "../support/comment_check_sandbox"

describe "comment_check" do
  include CommentCheckAssertions

  let(:sandbox) { CommentCheckSandbox.new }
  after { sandbox.cleanup }

  describe "差し戻すもの" do
    it "コメントを足した Edit を差し戻し、足した行と直す前に書く1行を示す" do
      out = sandbox.edit("/x/a.py", "x = 1", "# 一時的な回避策\nx = 1")

      assert_equal "block", out["decision"]
      assert_includes out["reason"], "- # 一時的な回避策"
      assert out["reason"].start_with?("【hook comment_check】")
      assert_includes out["reason"], "（hook comment_check の指摘で直す）"
      assert_equal "【hook comment_check】足されたコメント 1 行を差し戻した", out["systemMessage"]
    end

    it "言語ごとのコメントの記号で見分ける" do
      cases = { "a.sh" => "# 説明", "a.rb" => "  # 説明", "a.ts" => "// 説明", "a.tsx" => "{/* 説明 */}",
                "a.js" => "/**\n * 説明\n */", "a.lua" => "-- 説明" }

      cases.each do |name, comment|
        assert_sent_back sandbox.edit("/x/#{name}", "", comment), name
      end
    end

    it "前からあるコメントの言い換えも差し戻す" do
      assert_sent_back sandbox.edit("/x/a.py", "# 古い説明", "# 新しい説明")
    end

    it "コメントを含む新しいファイルの Write を差し戻す" do
      assert_sent_back sandbox.write_tool("/x/a.py", "#!/usr/bin/env python3\n# 説明\n")
    end

    it "Write では、前の中身に無かったコメントだけを差し戻す" do
      out = sandbox.write_tool("/x/a.py", "# 前からある\n# 足した\n", original: "# 前からある\n")

      assert_includes out["reason"], "足した"
      refute_includes out["reason"], "前からある"
    end

    it "拡張子の無いファイルは shebang で見分ける（Edit では今のファイルの1行目を読む）" do
      script = sandbox.script("wt", "#!/usr/bin/env zsh\n")

      assert_sent_back sandbox.write_tool("/x/wt", "#!/bin/sh\n# 説明\n")
      assert_sent_back sandbox.edit(script, "", "# 説明")
    end

    it "全角の空白で字下げしたコメントも差し戻す" do
      assert_sent_back sandbox.edit("/x/a.rb", "", "\u3000# 説明")
    end
  end

  describe "通すもの" do
    it "コメントの無いコードは通す" do
      assert_passed sandbox.edit("/x/a.py", "x = 1", "x = 2  \nurl = 'http://example.com'")
    end

    it "コメントをそのまま残す・動かす・消すのは通す" do
      assert_passed sandbox.edit("/x/a.py", "# 説明\nx = 1", "if y:\n    # 説明\n    x = 2")
      assert_passed sandbox.edit("/x/a.py", "# 説明\nx = 1", "x = 1")
      assert_passed sandbox.write_tool("/x/a.py", "# 説明\n", original: "# 説明\n")
    end

    it "shebang と道具への指示は通す" do
      cases = {
        "a.sh" => ["#!/bin/sh", "# shellcheck disable=SC2086"],
        "a.py" => ["x = 1", "# type: ignore", "# noqa: E501", "# -*- coding: utf-8 -*-"],
        "a.rb" => ["# frozen_string_literal: true", "# rubocop:disable Style/Foo"],
        "a.ts" => ["// eslint-disable-next-line", "/* eslint-disable */", "{/* @ts-expect-error */}",
                   '/// <reference types="vite/client" />']
      }

      cases.each do |name, lines|
        assert_passed sandbox.edit("/x/#{name}", "", lines.join("\n")), name
      end
    end

    it "文書と設定のファイルは見ない" do
      ["a.md", "a.json", "a.yml", "a.toml", ".gitconfig", "Brewfile"].each do |name|
        assert_passed sandbox.write_tool("/x/#{name}", "# 見出し\n// 説明\n"), name
      end
    end
  end

  describe "「理由: 」と「例: 」" do
    it "「理由: 」は1回目だけ、外の道具の癖かを問うて差し戻し、2回目は通す" do
      reason = "// 理由: Safari は 100vh にツールバーを含める"

      first = sandbox.edit("/x/a.ts", "", reason)

      assert_equal "block", first["decision"]
      assert first["reason"].start_with?("【hook comment_check】")
      assert_includes first["reason"], "- #{reason}"
      assert_includes first["reason"], "自分のコードでは直せない物か確かめる"
      assert_includes first["reason"], "（hook comment_check の指摘で直す）"
      sandbox.edit("/x/a.ts", reason, "")
      assert_passed sandbox.edit("/x/a.ts", "", "  #{reason}")
    end

    it "「例: 」は1回目だけ、具体的な例かを問うて差し戻し、2回目は通す" do
      example = "# 例: ~/work/toypo-api"

      first = sandbox.edit("/x/a.sh", "", example)

      assert_equal "block", first["decision"]
      assert_includes first["reason"], "- #{example}"
      assert_includes first["reason"], "出力や値の具体的な例か確かめる"
      refute_includes first["reason"], "外の道具の癖"
      sandbox.edit("/x/a.sh", example, "")
      assert_passed sandbox.edit("/x/a.sh", "", example)
    end

    it "新しい「例: 」と「理由: 」は、それぞれの問いで差し戻す" do
      out = sandbox.edit("/x/a.py", "", "# 例: 1\n# 理由: A")

      assert_includes out["reason"], "出力や値の具体的な例か確かめる"
      assert_includes out["reason"], "自分のコードでは直せない物か確かめる"
      assert_equal "【hook comment_check】足されたコメント 2 行を差し戻した", out["systemMessage"]
    end

    it "確かめ済みの「理由: 」は、別の行・別のファイル・別のセッションには効かない" do
      sandbox.edit("/x/a.py", "", "# 理由: A")

      assert_sent_back sandbox.edit("/x/a.py", "", "# 理由: B")
      assert_sent_back sandbox.edit("/x/b.py", "", "# 理由: A")
      assert_sent_back sandbox.edit("/x/a.py", "", "# 理由: A", session_id: "s2")
    end

    it "差し戻すコメントと新しい「理由: 」は、1つの返事にまとめる" do
      out = sandbox.edit("/x/a.py", "", "# 説明\n# 理由: A")

      assert_includes out["reason"], "- # 説明"
      assert_includes out["reason"], "- # 理由: A"
      assert_equal "【hook comment_check】足されたコメント 2 行を差し戻した", out["systemMessage"]
      assert_equal 1, out["reason"].scan("【hook comment_check】").size
    end
  end

  it "--help で、何に反応し何を返すかを出す" do
    assert_includes sandbox.help_text, "PostToolUse"
  end
end
