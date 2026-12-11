# 朝の続きの記録（polish-2）

計画は `docs/plans/2026-12-12-polish-2.md`。順番は 11 → 12 → 10。

## 11 テストの置き場

テストと support を、リポジトリの直下の `test/` へ移した。

```
test/
├── bin/       wt・hc_bg・portless_switch・ide・obs・git_pickers（git-bc と git-fixup）
├── scripts/   link・herdr_mods・portless_proxy・run_tests
├── hooks/     comment_check・guard_bash・obsidian_link・quiz_grade・reply_check
├── wt/        wt_recipes（wt/work/*/.wt.sh）
└── support/   sandbox.rb と、道具ごとの <道具>_sandbox.rb（hook の分も同じ所に）
```

決めたこと:
- 道具の場所は `Sandbox::DOTFILES`（リポジトリの直下）から書く。`File.expand_path("../../..", __dir__)` の数え方を各 support に持たない
- hook の support も `test/support/` に置く（土台の `sandbox.rb` と同じ所。`../../../../scripts/test/support/sandbox` のような上り下りが消える）
- `test/` は `link.rb` の対象外（`NOT_PACKAGES`）。テストを1つ足した
- Python のテスト（`test_statusline_usage.py`・doc の `test_*_check.py`・`test_nvim_keys.py`）は、12 で Ruby にするときに `test/` へ移す

## 12 Python の残りを Ruby に

| 元 | 新 | 行数 |
|---|---|---|
| `statusline.py` + `statusline-usage.py` | `statusline.rb`（`usage` で画面から読む） | 104 → 81 |
| `skills/lead/scripts/pick_name.py` | `pick_name.rb` | 37 → 26 |
| `skills/doc/scripts/brief_check.py`・`page_check.py`・`examples.py` | `brief_check.rb`・`page_check.rb` | 259 → 195 |
| `skills/essence/scripts/lint.py` | `lint.rb` | 165 → 164 |
| `skills/code-evidence/scripts/evidence.py` | `evidence.rb` | 211 → 286 |
| `scripts/test_nvim_keys.py` | `test/nvim/keymaps_test.rb` | 73 → 52（support 込み） |

テストは `test/claude/`・`test/skills/<スキル>/`・`test/nvim/`。nihongo の scripts は外の物（LICENSE が AnIT012 の MIT、version 2.3.1）なので触らない。

決めたこと:
- `statusline-usage` は `statusline.rb usage` に畳む。ステータス行の書式を知るのが1つのファイルになり、`require` で隣を読む仕掛けが要らない
- `pick_name` の `LEAD_CHARACTERS` はやめ、テストは `HOME` を差し替える。doc の `DOC_EXAMPLES` も同じくやめた（例のフォルダが無ければテストを飛ばす）
- evidence.rb は、確認済みのハッシュを今の evidence.json と合わせるため、Python の `json.dumps(sort_keys=True)` と同じ文字列を作る（`json_as_python_sort_keys_dumps`）。evidence が 211 → 286 に増えたのは、それと `--help` の USAGE（元は docstring）、引数の検査を自前で持つため
- 新旧を並べて確かめた: statusline は 26 通りの JSON で出力が一致、`usage` は本物の画面で一致。pick_name は本物の hc で両方が名前を返す。evidence は toypo-api の evidence.json 3本で出力と終了コードが一致。lint は 236 通りで一致。brief_check・page_check は例の 12 本で一致
- 名前を変えた物（リードへ報告済み）: `~/.claude/statusline-usage.py` → `~/.claude/statusline.rb usage`、`pick_name.py` → `pick_name.rb`、settings.json の statusLine → `~/.claude/statusline.rb`

## 10 Homebrew の Ruby へ（b04d14b）

入ったのは ruby 4.0.10（minitest 6.0.0）。

決めたこと:
- 「どの Ruby で動かすか」を書くのは、道具の1行目 `#!/opt/homebrew/opt/ruby/bin/ruby` だけ。hook も実行できるファイルにして、settings.json の登録は `~/.claude/hooks/<名前>/<名前>.rb` だけ
- テストは run_tests.rb を動かしている Ruby（`RbConfig.ruby`）で流し、Sandbox の `run_ruby` と偽のコマンドの1行目も同じ物を使う。テストの側に Ruby の場所を書かない
- 1行目がそろっていて実行できること、settings.json に Ruby の場所が無いことは、`test/ruby_tools_test.rb` が見張る（文の決まりでなく検査で守る）
- Python のテストは無くなったので、run_tests.rb の Python の分岐を外した
- 4.0 には webrick が無いので、hc-bg のテストの「答える URL」は TCPServer で立てる
- wt の 2.6 の回り道（`Socket.tcp` を避ける理由のコメント、空の配列の整形）を外した。4.0 の `JSON.pretty_generate([])` は `[]` を返す
- `mise.toml` の link は packages の後（link.rb が Homebrew の Ruby で動くため）。Brewfile に `ruby`

### 4.0 の書き方へ（持ち主の念押し「最新の書き方でクリーンに」）

道具・hook・scripts・skills・テストと support を一通り直した。振る舞いは変えず、テストは 24 本とも通る。
- 値を変えない Struct は Data.define（wt の Repository・Worktree、Sandbox::Run、comment_check の Finding など）。中身を書き換える物（page_check の Block、evidence の Fact）は Struct・class のまま
- 1行で済むメソッドは `def name = …`、1引数の短いブロックは `it`、キーワード引数は省略形（`force:`）、定数の `.freeze` は外す
- hook の入力の JSON は、パターンマッチで形を確かめて読む（comment_check・reply_check・obsidian_link）
- 入れ子のブロック、2つ以上のことをするメソッド、JSON のキーが文字列で Hash パターンにならない所は、元の書き方のまま
- 新旧を並べて確かめた: lint は 208 通り、evidence は evidence.json 5本で出力が一致

残したこと:
- `mise.toml` の ruby 3.3.14（nvim の ruby-lsp 0.26.11、prism 1.9.0）はそのままでよい。nvim --headless で `bin/bin/wt` と `test/bin/wt_test.rb` を開き、ruby_lsp に `textDocument/diagnostic` を直接たずねると、どちらも 0 件。同じ手順で wt のバッファだけに `def broken(` を足すと 8 件出るので、構文エラーは拾える状態で、4.0 の書き方（`it`・`def name = …`・`force:`）は構文エラーにならない。決めてほしいことは無し
