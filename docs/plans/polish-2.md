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
